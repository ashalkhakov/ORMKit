/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMFormStore.h"
#import "ORMForm+Store.h"
#import "ORMFormPrivate.h"
#import <CoreData/CoreData.h>

@implementation ORMFormStore
{
	BOOL (^_saving)(NSManagedObjectContext *, NSError **);
}

- (instancetype)initWithContext:(NSManagedObjectContext *)context
                         saving:(BOOL (^)(NSManagedObjectContext *, NSError **))saving
{
	if ((self = [super init])) {
		_context = context;
		_saving = [saving copy];
	}
	return self;
}

- (void)readKey:(NSString *)key
           form:(ORMForm *)form
     completion:(void (^)(NSDictionary<NSString *, id> *, NSString *, NSError *))completion
{
	NSError *error = nil;
	NSDictionary *instance = [form readKey:key inContext:_context error:&error];
	completion(instance, nil, instance != nil ? nil : error);
}

- (void)choicesNamed:(NSString *)name
                form:(ORMForm *)form
              values:(NSDictionary<NSString *, id> *)values
          completion:(void (^)(NSArray<NSString *> *, NSError *))completion
{
	NSError *error = nil;
	NSArray *keys = [form choicesNamed:name values:values inContext:_context error:&error];
	completion(keys, keys != nil ? nil : error);
}

- (void)identifiedKeyNamed:(NSString *)name
                      form:(ORMForm *)form
                    values:(NSDictionary<NSString *, id> *)values
                completion:(void (^)(NSString *, NSError *))completion
{
	NSError *error = nil;
	NSString *key = [form identifiedKeyNamed:name values:values inContext:_context error:&error];
	completion(key, key != nil ? nil : error);
}

- (void)throughValuesOf:(NSDictionary<NSString *, id> *)values
                   form:(ORMForm *)form
             completion:(void (^)(NSDictionary<NSString *, NSString *> *))completion
{
	completion([form throughValuesOf:values inContext:_context]);
}

/* Every anchor written into the context and the context saved once; a
 * refusal said by element, or, where no element is said, why. */
- (void)saveForms:(NSArray<ORMForm *> *)forms
        instances:(NSArray<NSDictionary<NSString *, id> *> *)instances
        originals:(NSArray *)originals
            etags:(NSArray *)etags
         prefixes:(NSArray<NSString *> *)prefixes
       completion:(void (^)(NSArray<NSString *> *, NSDictionary<NSString *, NSString *> *, NSError *))completion
{
	(void)originals;
	(void)etags;
	NSDictionary *errors = nil;
	NSError *failure = nil;
	NSArray *saved = [ORMForm saveForms:forms instances:instances prefixes:prefixes inContext:_context saving:_saving
	                             errors:&errors error:&failure];
	if (saved == nil) {
		completion(nil, [errors count] > 0 ? errors : @{ [prefixes firstObject] ?: @"" : failure.localizedDescription ?: @"Not saved." }, nil);
		return;
	}
	NSMutableArray *keys = [NSMutableArray array];
	for (NSUInteger i = 0; i < [forms count]; i++) {
		ORMForm *form = [forms objectAtIndex:i];
		[keys addObject:ORMFormText([[saved objectAtIndex:i] valueForKey:form.keyElement], nil, nil)];
	}
	completion(keys, nil, nil);
}

@end
