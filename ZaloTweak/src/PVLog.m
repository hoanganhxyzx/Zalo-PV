#import "PVLog.h"

NSURL *PVLogFile(void) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [docs URLByAppendingPathComponent:@"PVCallRecords" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir URLByAppendingPathComponent:@"pvzalo.log"];
}

void PVLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[PVZalo] %@", line);
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("pv.log", DISPATCH_QUEUE_SERIAL); });
    NSString *stamped = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], line];
    dispatch_async(q, ^{
        NSURL *log = PVLogFile();
        NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:log.path error:nil];
        if ([attrs fileSize] > 2 * 1024 * 1024) [NSFileManager.defaultManager removeItemAtURL:log error:nil];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:log.path];
        if (!h) { [stamped writeToURL:log atomically:NO encoding:NSUTF8StringEncoding error:nil]; return; }
        [h seekToEndOfFile];
        [h writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    });
}
