// SPDX-License-Identifier: GPL-3.0-or-later
// PVRebind — see PVRebind.h. Written for Zalỏ Business by iOSVN.
//
// How it works: an image that calls an external C function does so through a
// pointer in one of its symbol-pointer sections (__got, __la_symbol_ptr ...).
// The image's indirect symbol table says which symbol each of those pointers
// stands for. For every image we find the pointers whose symbol is one of the
// requested names and store the replacement there. The real function is taken
// from dlsym, never from a pointer we are about to overwrite.
//
// Only __DATA and __DATA_CONST are touched. Pointers in __AUTH/__AUTH_CONST
// are signed (arm64e system images) and an unsigned value there would crash,
// and our own image is left alone so the replacements can call the originals.

#include "PVRebind.h"

#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <stdatomic.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>

// The binding table is published copy-on-write: readers (the dyld callback,
// possibly on another thread during a dlopen) take one atomic snapshot and
// never block; writers build a new table and swap it in. Old tables are kept
// (a few bytes) so a reader can never see freed memory. No lock is held while
// calling into dyld, so a concurrent dlopen cannot deadlock against us.
typedef struct { size_t count; PVRebinding items[]; } PVTable;
static _Atomic(PVTable *) gTable;
static pthread_mutex_t gWriteLock = PTHREAD_MUTEX_INITIALIZER;
static atomic_int gRegistered;
static _Atomic(const struct mach_header *) gSelf;

static void PVPatchSection(const PVTable *table, const struct section_64 *sect, intptr_t slide,
                           const struct nlist_64 *symtab, uint32_t nsyms, const char *strtab, uint32_t strsize,
                           const uint32_t *indirect, uint32_t nindirect, int readOnly) {
    uint32_t n = (uint32_t)(sect->size / sizeof(void *));
    if (sect->reserved1 >= nindirect || n > nindirect - sect->reserved1) return;
    const uint32_t *indices = indirect + sect->reserved1;
    void **ptrs = (void **)((uintptr_t)slide + sect->addr);
    int opened = 0;
    vm_prot_t original = VM_PROT_READ;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t idx = indices[i];
        if (idx & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL)) continue;
        if (idx >= nsyms) continue;
        uint32_t strx = symtab[idx].n_un.n_strx;
        if (strx == 0 || strx >= strsize) continue;
        const char *name = strtab + strx;
        size_t room = strsize - strx;
        if (room < 2 || name[0] != '_' || name[1] == 0 || !memchr(name, 0, room)) continue;
        for (size_t b = 0; b < table->count; b++) {
            if (strcmp(name + 1, table->items[b].name) != 0) continue;
            if (ptrs[i] == table->items[b].replacement) break;
            if (readOnly && !opened) {
                // Remember what the pages were, so exactly that is put back.
                vm_address_t region = (vm_address_t)ptrs;
                vm_size_t regionSize = 0;
                vm_region_basic_info_data_64_t info;
                mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
                mach_port_t object = MACH_PORT_NULL;
                if (vm_region_64(mach_task_self(), &region, &regionSize, VM_REGION_BASIC_INFO_64,
                                 (vm_region_info_t)&info, &infoCount, &object) == KERN_SUCCESS &&
                    region <= (vm_address_t)ptrs) original = info.protection;
                if (!(original & VM_PROT_WRITE)) {
                    vm_address_t start = (vm_address_t)ptrs & ~(vm_address_t)(vm_page_size - 1);
                    vm_size_t len = (vm_address_t)(ptrs + n) - start;
                    if (vm_protect(mach_task_self(), start, len, 0, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) return;
                    opened = 1;
                }
            }
            ptrs[i] = table->items[b].replacement;
            break;
        }
    }
    if (opened) {
        vm_address_t start = (vm_address_t)ptrs & ~(vm_address_t)(vm_page_size - 1);
        vm_protect(mach_task_self(), start, (vm_address_t)(ptrs + n) - start, 0, original);
    }
}

// Next load command, or NULL if the table is malformed (zero / oversized cmdsize).
static const struct load_command *PVNextCommand(const struct mach_header *header, const struct load_command *lc) {
    const char *begin = (const char *)((const struct mach_header_64 *)header + 1);
    const char *end = begin + header->sizeofcmds;
    if (!lc) return header->ncmds && header->sizeofcmds >= sizeof(struct load_command) ? (const struct load_command *)begin : NULL;
    if (lc->cmdsize < sizeof(struct load_command) || (const char *)lc + lc->cmdsize > end) return NULL;
    const struct load_command *next = (const struct load_command *)((const char *)lc + lc->cmdsize);
    return (const char *)next + sizeof(struct load_command) <= end ? next : NULL;
}

static int PVCommandFits(const struct mach_header *header, const struct load_command *lc) {
    const char *end = (const char *)((const struct mach_header_64 *)header + 1) + header->sizeofcmds;
    return lc->cmdsize >= sizeof(struct load_command) && (const char *)lc + lc->cmdsize <= end;
}

static void PVPatchImage(const PVTable *table, const struct mach_header *header, intptr_t slide) {
    if (!table || !table->count || !header || header == atomic_load(&gSelf) || header->magic != MH_MAGIC_64) return;
    const struct segment_command_64 *linkedit = NULL;
    const struct symtab_command *symcmd = NULL;
    const struct dysymtab_command *dycmd = NULL;
    const struct load_command *lc = PVNextCommand(header, NULL);
    for (uint32_t i = 0; lc && i < header->ncmds; i++, lc = PVNextCommand(header, lc)) {
        if (!PVCommandFits(header, lc)) return;
        if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64) &&
            !strncmp(((const struct segment_command_64 *)lc)->segname, SEG_LINKEDIT, 16))
            linkedit = (const struct segment_command_64 *)lc;
        else if (lc->cmd == LC_SYMTAB && lc->cmdsize >= sizeof(struct symtab_command)) symcmd = (const struct symtab_command *)lc;
        else if (lc->cmd == LC_DYSYMTAB && lc->cmdsize >= sizeof(struct dysymtab_command)) dycmd = (const struct dysymtab_command *)lc;
    }
    if (!linkedit || !symcmd || !dycmd || !dycmd->nindirectsyms) return;
    uint64_t lo = linkedit->fileoff, hi;
    if (__builtin_add_overflow(linkedit->fileoff, linkedit->filesize, &hi)) return;
    if (symcmd->symoff < lo || symcmd->symoff + (uint64_t)symcmd->nsyms * sizeof(struct nlist_64) > hi) return;
    if (symcmd->stroff < lo || symcmd->stroff + (uint64_t)symcmd->strsize > hi) return;
    if (dycmd->indirectsymoff < lo || dycmd->indirectsymoff + (uint64_t)dycmd->nindirectsyms * sizeof(uint32_t) > hi) return;
    uintptr_t base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *symtab = (const struct nlist_64 *)(base + symcmd->symoff);
    const char *strtab = (const char *)(base + symcmd->stroff);
    const uint32_t *indirect = (const uint32_t *)(base + dycmd->indirectsymoff);

    lc = PVNextCommand(header, NULL);
    for (uint32_t i = 0; lc && i < header->ncmds; i++, lc = PVNextCommand(header, lc)) {
        if (!PVCommandFits(header, lc)) return;
        if (lc->cmd != LC_SEGMENT_64 || lc->cmdsize < sizeof(struct segment_command_64)) continue;
        const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
        if ((uint64_t)seg->nsects * sizeof(struct section_64) > lc->cmdsize - sizeof(struct segment_command_64)) continue;
        int isConst = !strncmp(seg->segname, "__DATA_CONST", 16);
        if (strncmp(seg->segname, SEG_DATA, 16) != 0 && !isConst) continue;
        const struct section_64 *sect = (const struct section_64 *)(seg + 1);
        for (uint32_t s = 0; s < seg->nsects; s++, sect++) {
            uint32_t type = sect->flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            PVPatchSection(table, sect, slide, symtab, symcmd->nsyms, strtab, symcmd->strsize, indirect, dycmd->nindirectsyms, isConst);
        }
    }
}

static void PVImageAdded(const struct mach_header *header, intptr_t slide) {
    PVPatchImage(atomic_load(&gTable), header, slide);
}

int PVRebindSymbols(const PVRebinding *bindings, size_t count) {
    if (!bindings || !count) return 0;
    if (!atomic_load(&gSelf)) {
        Dl_info info;
        if (dladdr((const void *)&PVRebindSymbols, &info)) atomic_store(&gSelf, (const struct mach_header *)info.dli_fbase);
    }
    // Resolve the real functions first, outside any lock.
    for (size_t i = 0; i < count; i++)
        if (bindings[i].original && !*bindings[i].original) *bindings[i].original = dlsym(RTLD_DEFAULT, bindings[i].name);

    pthread_mutex_lock(&gWriteLock);
    PVTable *old = atomic_load(&gTable);
    size_t have = old ? old->count : 0;
    PVTable *table = malloc(sizeof(PVTable) + sizeof(PVRebinding) * (have + count));
    if (!table) { pthread_mutex_unlock(&gWriteLock); return -1; }
    table->count = have + count;
    if (have) memcpy(table->items, old->items, sizeof(PVRebinding) * have);
    memcpy(table->items + have, bindings, sizeof(PVRebinding) * count);
    atomic_store(&gTable, table);          // `old` is intentionally never freed
    pthread_mutex_unlock(&gWriteLock);

    if (atomic_exchange(&gRegistered, 1) == 0) {
        // Replays every loaded image, then follows each new one.
        _dyld_register_func_for_add_image(PVImageAdded);
    } else {
        for (uint32_t i = 0; i < _dyld_image_count(); i++)
            PVPatchImage(table, _dyld_get_image_header(i), _dyld_get_image_vmaddr_slide(i));
    }
    return 0;
}
