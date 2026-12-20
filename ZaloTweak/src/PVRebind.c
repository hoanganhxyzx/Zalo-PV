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
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>

static PVRebinding *gBindings;
static size_t gCount;
static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static const struct mach_header *gSelf;

static void PVPatchSection(const struct section_64 *sect, intptr_t slide,
                           const struct nlist_64 *symtab, const char *strtab,
                           const uint32_t *indirect, uint32_t nindirect, int readOnly) {
    uint32_t n = (uint32_t)(sect->size / sizeof(void *));
    if (sect->reserved1 >= nindirect || n > nindirect - sect->reserved1) return;
    const uint32_t *indices = indirect + sect->reserved1;
    void **ptrs = (void **)((uintptr_t)slide + sect->addr);
    int opened = 0;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t idx = indices[i];
        if (idx & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL)) continue;
        const char *name = strtab + symtab[idx].n_un.n_strx;
        if (name[0] != '_' || name[1] == 0) continue;
        for (size_t b = 0; b < gCount; b++) {
            if (strcmp(name + 1, gBindings[b].name) != 0) continue;
            if (ptrs[i] == gBindings[b].replacement) break;
            if (readOnly && !opened) {
                vm_address_t start = (vm_address_t)ptrs & ~(vm_address_t)(vm_page_size - 1);
                vm_size_t len = (vm_address_t)(ptrs + n) - start;
                if (vm_protect(mach_task_self(), start, len, 0, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) return;
                opened = 1;
            }
            ptrs[i] = gBindings[b].replacement;
            break;
        }
    }
    if (opened) {
        vm_address_t start = (vm_address_t)ptrs & ~(vm_address_t)(vm_page_size - 1);
        vm_protect(mach_task_self(), start, (vm_address_t)(ptrs + n) - start, 0, VM_PROT_READ);
    }
}

static void PVPatchImage(const struct mach_header *header, intptr_t slide) {
    if (!header || header == gSelf || header->magic != MH_MAGIC_64) return;
    const struct segment_command_64 *linkedit = NULL;
    const struct symtab_command *symcmd = NULL;
    const struct dysymtab_command *dycmd = NULL;
    const struct load_command *lc = (const struct load_command *)((const struct mach_header_64 *)header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)lc)->segname, SEG_LINKEDIT))
            linkedit = (const struct segment_command_64 *)lc;
        else if (lc->cmd == LC_SYMTAB) symcmd = (const struct symtab_command *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dycmd = (const struct dysymtab_command *)lc;
    }
    if (!linkedit || !symcmd || !dycmd || !dycmd->nindirectsyms) return;
    uintptr_t base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *symtab = (const struct nlist_64 *)(base + symcmd->symoff);
    const char *strtab = (const char *)(base + symcmd->stroff);
    const uint32_t *indirect = (const uint32_t *)(base + dycmd->indirectsymoff);

    lc = (const struct load_command *)((const struct mach_header_64 *)header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
        int isConst = !strcmp(seg->segname, "__DATA_CONST");
        if (strcmp(seg->segname, SEG_DATA) != 0 && !isConst) continue;
        const struct section_64 *sect = (const struct section_64 *)(seg + 1);
        for (uint32_t s = 0; s < seg->nsects; s++, sect++) {
            uint32_t type = sect->flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            PVPatchSection(sect, slide, symtab, strtab, indirect, dycmd->nindirectsyms, isConst);
        }
    }
}

static void PVImageAdded(const struct mach_header *header, intptr_t slide) {
    pthread_mutex_lock(&gLock);
    PVPatchImage(header, slide);
    pthread_mutex_unlock(&gLock);
}

int PVRebindSymbols(const PVRebinding *bindings, size_t count) {
    if (!bindings || !count) return 0;
    pthread_mutex_lock(&gLock);
    if (!gSelf) {
        Dl_info info;
        if (dladdr((const void *)&PVRebindSymbols, &info)) gSelf = (const struct mach_header *)info.dli_fbase;
    }
    PVRebinding *grown = realloc(gBindings, sizeof(PVRebinding) * (gCount + count));
    if (!grown) { pthread_mutex_unlock(&gLock); return -1; }
    gBindings = grown;
    for (size_t i = 0; i < count; i++) {
        gBindings[gCount + i] = bindings[i];
        if (bindings[i].original && !*bindings[i].original) *bindings[i].original = dlsym(RTLD_DEFAULT, bindings[i].name);
    }
    int first = gCount == 0;
    gCount += count;
    if (first) {
        pthread_mutex_unlock(&gLock);
        // Runs the callback for every image already loaded, then for each new one.
        _dyld_register_func_for_add_image(PVImageAdded);
        return 0;
    }
    for (uint32_t i = 0; i < _dyld_image_count(); i++) PVPatchImage(_dyld_get_image_header(i), _dyld_get_image_vmaddr_slide(i));
    pthread_mutex_unlock(&gLock);
    return 0;
}
