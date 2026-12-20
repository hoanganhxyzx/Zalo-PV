#import <Foundation/Foundation.h>
/// Appends a line to Documents/PVCallRecords/pvzalo.log (and NSLog).
void PVLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
NSURL *PVLogFile(void);
