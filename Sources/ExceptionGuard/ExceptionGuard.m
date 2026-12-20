#import "ExceptionGuard.h"

NSException *ExceptionThrownBy(void (NS_NOESCAPE ^work)(void)) {
  @try {
    work();
  } @catch (NSException *exception) {
    return exception;
  }
  return nil;
}
