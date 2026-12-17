/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMFormSource.h"

@class NSManagedObjectContext;

/* A form's source in the app's own store (ORMFormSource.h): read through
 * the context by ORMRuntime's interpreter, and saved by writing the values
 * into its objects (ORMForm+Store.h). Every answer comes before the call
 * returns, on the context's queue.
 *
 * Saved by saving (the app's way: its keys, derivations and rules first),
 * or by the context's -save: where it is nil. A refused save puts the
 * objects back as they were; the rest of the context is its owner's. */
@interface ORMFormStore : NSObject <ORMFormSource>
- (instancetype)initWithContext:(NSManagedObjectContext *)context
                         saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving;
@property (nonatomic, readonly, strong) NSManagedObjectContext *context;
@end
