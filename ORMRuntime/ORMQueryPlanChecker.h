/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMValidator.h"

/* What a rule's plan check (a constraint query's: { plan = ...; }) asks of
 * an object, by ORMRuntime's interpreter: the plan's condition as a
 * predicate over the object, made once for each plan and model, or the
 * plan asked of the object by the interpreter where a predicate cannot say
 * it (a value computed) or would count objects the context has deleted.
 * ORMValidator's plan checker unless it is given another. */
@interface ORMQueryPlanChecker : NSObject <ORMPlanChecking>
@end
