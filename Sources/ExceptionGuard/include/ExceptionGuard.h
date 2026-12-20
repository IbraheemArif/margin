#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Does some work and returns the exception that broke it off, or nil if it was done to the end.
///
/// Swift can't catch what Apple's older frameworks throw, and the app would close with everything in it. This is for
/// single calls that a file can make fail. The work should be that one call and nothing else: Swift doesn't tidy up
/// behind an exception, so what it held at that moment is never let go. Whatever threw may be left half done, and
/// shouldn't be used again.
FOUNDATION_EXPORT NSException *_Nullable ExceptionThrownBy(void (NS_NOESCAPE ^work)(void))
    NS_SWIFT_NAME(exceptionThrown(by:));

NS_ASSUME_NONNULL_END
