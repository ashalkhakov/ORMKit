/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import <Foundation/Foundation.h>

@class ORMForm;

/* Where a form session (ORMFormSession.h) reads and saves its form: the
 * app's own store (ORMFormStore) or the model's OData service
 * (ORMFormService). Each answer comes back through its completion, once:
 * the store's before the call returns, the service's when its answers
 * have come, on whatever queue its transport answers on. Nothing here
 * waits; a page, which cannot, runs the same sources.
 *
 * Values are the instance's (ORMForm.h): each element's text by its name,
 * a repeat's its rows. */
@protocol ORMFormSource <NSObject>

/* The object of the key as the form reads it, and its version where the
 * source keeps one (the service's ETag); nil, and why, where there is none
 * or it cannot be read. */
- (void)readKey:(NSString *)key
           form:(ORMForm *)form
     completion:(void (^)(NSDictionary<NSString *, id> *instance, NSString *etag, NSError *error))completion;

/* A reference's choices for the values: their keys, in order; nil, and
 * why, where they cannot be read. */
- (void)choicesNamed:(NSString *)name
                form:(ORMForm *)form
              values:(NSDictionary<NSString *, id> *)values
          completion:(void (^)(NSArray<NSString *> *keys, NSError *error))completion;

/* The key of the object the values entered find (an order's customer, by
 * email): "" where none has them, or none is entered; nil, and why, where
 * it cannot be read. */
- (void)identifiedKeyNamed:(NSString *)name
                      form:(ORMForm *)form
                    values:(NSDictionary<NSString *, id> *)values
                completion:(void (^)(NSString *key, NSError *error))completion;

/* What is shown through the references (an order's supplier's name), as
 * their objects have it now; none where the source shows only what was
 * read with the form. */
- (void)throughValuesOf:(NSDictionary<NSString *, id> *)values
                   form:(ORMForm *)form
             completion:(void (^)(NSDictionary<NSString *, NSString *> *through))completion;

/* The anchors' values saved as one (docs/FORMS.md: a form made or changed
 * with others; several sessions saved together): each one's key, in order.
 * Where the save is refused, what each was refused for, by its elements,
 * each anchor's with its prefix before them (a session's own: "" for the
 * form, "NewSupplier/" for a part, "NewSupplier/contact/contactName"), the
 * prefix alone for what is of no element; where it could not be sent, why.
 * Each original is the values as last read (NSNull for a new one), each
 * etag their version (NSNull for none), for a source that sends only what
 * changed. */
- (void)saveForms:(NSArray<ORMForm *> *)forms
        instances:(NSArray<NSDictionary<NSString *, id> *> *)instances
        originals:(NSArray *)originals
            etags:(NSArray *)etags
         prefixes:(NSArray<NSString *> *)prefixes
       completion:(void (^)(NSArray<NSString *> *keys, NSDictionary<NSString *, NSString *> *errors, NSError *error))completion;
@end
