/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMForm.h"

@class NSManagedObjectModel, ORMQueryOData;

/* What to send the service to save the form: the method, the path under
 * the service root, the headers and the JSON body. */
@interface ORMFormRequest : NSObject
/* "POST" for a new object, "PATCH" for one changed. */
@property (nonatomic, readonly, copy) NSString *method;
/* "FillUps", "FillUps(42)". */
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, id> *body;
- (NSData *)bodyData;
@end

/* A form against the model's OData service (docs/FORMS.md, In and out):
 * its read, choices and references found as ORMQueryOData requests, and
 * its save as an ORMFormRequest, which the host sends; what the service
 * refuses, by element. Every name is the service's. */
@interface ORMForm (ORMService)
/* The read of the key as requests to the model's service, and a choices
 * plan's; their rows go through -instanceOfRow: and the choice's key. */
- (ORMQueryOData *)readRequestForKey:(NSString *)key model:(NSManagedObjectModel *)model error:(NSError **)error;
/* A repeat's rows linked to the object of the key, as a request. */
- (ORMQueryOData *)rowsRequestOfRepeat:(NSString *)name
                              linkedTo:(NSString *)key
                                 model:(NSManagedObjectModel *)model
                                 error:(NSError **)error;
- (ORMQueryOData *)identifyRequestNamed:(NSString *)name
                                 values:(NSDictionary<NSString *, id> *)values
                                  model:(NSManagedObjectModel *)model
                                  error:(NSError **)error;
- (ORMQueryOData *)choicesRequestNamed:(NSString *)name
                                values:(NSDictionary<NSString *, id> *)values
                                 model:(NSManagedObjectModel *)model
                                 error:(NSError **)error;
/* What saves the instance: a POST of each element written that has a
 * value, where it has no key or no original; else a PATCH of those that differ from the original,
 * with the ETag read (If-Match). A reference is bound
 * ("Vehicle@odata.bind": "Vehicles(7)"); names are the service's. An owned
 * object's are nested in it, and a repeat's rows under its navigation
 * property: all of them in a POST (a deep insert, each new one given a key
 * where the key is a UUID or text), in a PATCH a delta of those added or
 * changed and those taken away ("@removed", reason "deleted"). nil, and
 * why, where a value is not of its type. */
- (ORMFormRequest *)saveRequestFor:(NSDictionary<NSString *, id> *)instance
                          original:(NSDictionary<NSString *, id> *)original
                              etag:(NSString *)etag
                             model:(NSManagedObjectModel *)model
                             error:(NSError **)error;
/* What submits the instance to the form's action: a POST of the action
 * (unbound, "ReceiveGoods"), its one parameter the anchor's entity named
 * so ("PurchaseOrder"), as a POST of a new one would send it, its key, its
 * owned objects and rows within. nil, and why, for a form with no action
 * or a value not of its type. */
- (ORMFormRequest *)actionRequestFor:(NSDictionary<NSString *, id> *)instance
                               model:(NSManagedObjectModel *)model
                               error:(NSError **)error;
/* What the service's error body (JSON) says of each element: a detail's or
 * the error's target, a property's name on the wire, by its element; the
 * rest under "". */
- (NSDictionary<NSString *, NSString *> *)elementErrorsOfResponse:(NSData *)body model:(NSManagedObjectModel *)model;
@end
