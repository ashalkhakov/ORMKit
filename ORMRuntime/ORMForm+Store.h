/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMForm.h"

@class NSManagedObject, NSManagedObjectContext;

/* A form against the app's own store (docs/FORMS.md, In and out): its
 * read, choices and references found in a Core Data context, by
 * ORMRuntime's interpreter, and its instance written into the context's
 * objects and saved. */
@interface ORMForm (ORMStore)
/* A repeat's rows linked to the object of the key, read in the context. */
- (NSArray<NSDictionary *> *)rowsLinkedTo:(NSString *)key inContext:(NSManagedObjectContext *)context error:(NSError **)error;

/* The object of the key read in the context, as the instance; nil, and why,
 * where there is none or it cannot be read. */
- (NSDictionary<NSString *, id> *)readKey:(NSString *)key
                                        inContext:(NSManagedObjectContext *)context
                                            error:(NSError **)error;
/* A reference's choices for the instance's values: their keys, in order. */
- (NSArray<NSString *> *)choicesNamed:(NSString *)name
                               values:(NSDictionary<NSString *, id> *)values
                            inContext:(NSManagedObjectContext *)context
                                error:(NSError **)error;
/* The key of the object the instance's values find, in the context: "" where
 * no object has them, or none is entered; nil, and why, where it cannot be
 * read. */
- (NSString *)identifiedKeyNamed:(NSString *)name
                          values:(NSDictionary<NSString *, id> *)values
                       inContext:(NSManagedObjectContext *)context
                           error:(NSError **)error;
/* Each element through a reference of the instance's (an order's
 * supplier's name), as the object the reference is to has it, in the
 * context: "" where it has none, or the reference none. */
- (NSDictionary<NSString *, NSString *> *)throughValuesOf:(NSDictionary<NSString *, id> *)instance
                                                inContext:(NSManagedObjectContext *)context;
/* The instance written into its object, found by its key or made (a key
 * given it where it has none), each reference found by its key, each
 * repeat's rows written into their objects linked to it (those it had and
 * the rows have not, deleted), and the context saved: the object saved. nil where it is refused, and what was
 * done to the object undone: errors then each element's message, by name
 * (what the store's validation, the model's rules at save among them, says
 * of its property), "" for what is said of no element. */
- (NSManagedObject *)save:(NSDictionary<NSString *, id> *)instance
                inContext:(NSManagedObjectContext *)context
                   errors:(NSDictionary<NSString *, NSString *> **)errors
                    error:(NSError **)error;
/* The same, saved as the app saves (its keys, derivations and rules first,
 * its own store's way): saving instead of the context's -save:. */
- (NSManagedObject *)save:(NSDictionary<NSString *, id> *)instance
                inContext:(NSManagedObjectContext *)context
                   saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving
                   errors:(NSDictionary<NSString *, NSString *> **)errors
                    error:(NSError **)error;
/* Several forms' instances written and saved as one: a form made or
 * changed with others (docs/FORMS.md), each of its anchors. Each object
 * saved, in order; nil where any is refused, every object put back as it
 * was, errors the first form's by its elements and each other's by its
 * name before them ("NewSupplier/contact/contactName"). */
+ (NSArray<NSManagedObject *> *)saveForms:(NSArray<ORMForm *> *)forms
                                instances:(NSArray<NSDictionary<NSString *, id> *> *)instances
                                inContext:(NSManagedObjectContext *)context
                                   saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving
                                   errors:(NSDictionary<NSString *, NSString *> **)errors
                                    error:(NSError **)error;
/* The same, each form's errors with its prefix before them
 * (ORMFormSource.h). */
+ (NSArray<NSManagedObject *> *)saveForms:(NSArray<ORMForm *> *)forms
                                instances:(NSArray<NSDictionary<NSString *, id> *> *)instances
                                 prefixes:(NSArray<NSString *> *)prefixes
                                inContext:(NSManagedObjectContext *)context
                                   saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving
                                   errors:(NSDictionary<NSString *, NSString *> **)errors
                                    error:(NSError **)error;
@end
