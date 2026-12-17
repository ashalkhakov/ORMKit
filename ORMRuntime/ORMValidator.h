/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMTables.h"

@class NSManagedObject;

/* What asks a rule's plan check of an object: whether the plan's condition
 * holds of it. ORMRuntime's is ORMQueryPlanChecker, by its interpreter. */
@protocol ORMPlanChecking <NSObject>
- (BOOL)plan:(ORMQueryPlan *)plan holdsOf:(NSManagedObject *)object;
@end

/* The model's rules Core Data cannot enforce, checked from the tables
 * (docs/RUNTIME.md, docs/COREDATA-MAPPING.md): what the generated
 * orm_validateConstraints: and orm_deonticViolations call.
 *
 * Each violation is an NSError like Core Data's own: NSCocoaErrorDomain,
 * NSManagedObjectValidationError, the rule's note in the model as its
 * description (its text where it has none), its text under
 * "ORMVerbalization", the object and the first property under
 * NSValidationObjectErrorKey and NSValidationKeyErrorKey, the constraint's
 * name under "ORMConstraint" and the properties under "ORMKeys". */
@interface ORMValidator : NSObject
- (instancetype)initWithTables:(ORMTables *)tables;
@property (nonatomic, readonly, strong) ORMTables *tables;
/* What it asks a plan check of; ORMQueryPlanChecker where none is given
 * (found by name: the validator does not import the interpreter). With
 * none, a rule whose check asks a plan is not checked: it is left to
 * whoever saves (the service). */
@property (nonatomic, strong) id<ORMPlanChecking> planChecker;
/* The validator of the tables of the name (+[ORMTables tablesNamed:]),
 * made once; nil, and why, where there are none. */
+ (instancetype)validatorNamed:(NSString *)name error:(NSError **)error;

/* The rules of the object's entity, and its ancestors', it does not meet:
 * the alethic ones, or the deontic. */
- (NSArray<NSError *> *)violationsOf:(NSManagedObject *)object deontic:(BOOL)deontic;
/* NO, with the alethic violations in the error, where there are any. */
- (BOOL)validate:(NSManagedObject *)object error:(NSError **)error;
/* Whether the check holds of the object. */
- (BOOL)check:(ORMRuleCheck *)check holdsOf:(NSManagedObject *)object;

/* The violations as one error: the one, or an
 * NSValidationMultipleErrorsError with them under NSDetailedErrorsKey. YES
 * where there are none. */
+ (BOOL)report:(NSArray<NSError *> *)violations error:(NSError **)error;
@end
