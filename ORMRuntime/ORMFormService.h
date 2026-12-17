/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMFormSource.h"

@class NSManagedObjectModel;
@protocol ODataTransport;

/* A form's source at the model's OData service (ORMFormSource.h): read as
 * the form's requests (ORMForm+Service.h), a page at a time, and saved as
 * one request, or as a $batch of one change set where the form has other
 * anchors; submitted to the form's action where it has one. Its names are
 * the model's, its requests sent by the transport (a sign-in's, with its
 * credentials). Each answer comes when the service's have, on whatever
 * queue the transport answers on. */
@interface ORMFormService : NSObject <ORMFormSource>
- (instancetype)initWithServiceRoot:(NSURL *)root model:(NSManagedObjectModel *)model transport:(id<ODataTransport>)transport;
@property (nonatomic, readonly, strong) NSURL *serviceRoot;
@property (nonatomic, readonly, strong) NSManagedObjectModel *model;
@end
