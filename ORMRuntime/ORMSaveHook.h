/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMTables.h"

@class NSManagedObjectContext;

/* What a context does before it saves (docs/DERIVATION.md, docs/RUNTIME.md),
 * by the model's tables: the generated -orm_prepareForSave: calls it.
 *
 * For each stored derivation, in the tables' order: the objects of its root
 * entity a change can reach (those changed, and those each changed object
 * reaches back along its ways back), each asked its plan as it is in the
 * context, unsaved changes and all, and its property set where what is
 * derived differs. An object whose property is set is a change too, which
 * the derivations after it, and the rules, see. */
@interface ORMSaveHook : NSObject
- (instancetype)initWithTables:(ORMTables *)tables;
@property (nonatomic, readonly, strong) ORMTables *tables;

/* All of it, for the context's inserted, updated and deleted objects,
 * its pending changes processed first (as save: does, so a deletion's
 * rules are applied; an object deleted counts for nothing after):
 * the derivations brought up to date, the joined types' members made, the
 * rules checked; NO, and the violations (one, or several as
 * NSValidationMultipleErrorsError's), where one breaks. What the
 * generated -orm_prepareForSave: does, and an OData service asks before
 * it saves (-[ODataService willSave], at the end of a change set). */
- (BOOL)prepareForSaveInContext:(NSManagedObjectContext *)context error:(NSError **)error;

/* The derivations brought up to date for what changed; the objects whose
 * properties were set added to it. NO, and why, where a plan cannot be
 * run against the context's model. */
- (BOOL)deriveInContext:(NSManagedObjectContext *)context changed:(NSMutableSet *)changed error:(NSError **)error;

/* The joined types' hub objects among those changed (tables.joined): a
 * new one's rows in its inner members made, a deleted one's deleted, a
 * changed one's joined again (+[ORMJoinedObject prepareType:...]). */
- (void)prepareJoinedInContext:(NSManagedObjectContext *)context
                       changed:(NSSet *)changed
                    violations:(NSMutableArray<NSError *> *)violations;

/* The rules checked again for each object changed (not deleted) whose
 * entity, or one above, has rules, and each a change reaches from others
 * (tables.ruleBacks): their alethic violations added. Nothing else need
 * call -orm_validateConstraints: for a save through the hook. */
- (void)checkInContext:(NSManagedObjectContext *)context
               changed:(NSSet *)changed
            violations:(NSMutableArray<NSError *> *)violations;

/* The objects of the entity a change can affect: those changed, and those
 * each changed object of an entity in backs reaches walking back:
 * @[ entity, @[ key, ... ] ]. */
+ (NSSet *)rootsOf:(NSString *)entityName
             backs:(NSArray<NSArray *> *)backs
           changed:(NSSet *)changed
         inContext:(NSManagedObjectContext *)context;
@end
