/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMForm+Service.h"
#import "ORMFormPrivate.h"
#import "ORMQueryOData.h"
#import <CoreData/CoreData.h>
#import <ODataKit/ODataPropertyMapper.h>
#import <ODataKit/ODataValue.h>

@interface ORMFormRequest ()
@property (nonatomic, readwrite, copy) NSString *method;
@property (nonatomic, readwrite, copy) NSString *path;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, id> *body;
@end

@implementation ORMFormRequest

- (NSData *)bodyData
{
	return [NSJSONSerialization dataWithJSONObject:self.body ?: @{} options:0 error:NULL];
}

@end

@implementation ORMForm (ORMService)

- (ORMQueryOData *)readRequestForKey:(NSString *)key model:(NSManagedObjectModel *)model error:(NSError **)error
{
	ORMQueryPlan *plan = [self.readPlan planBinding:@{ self.keyElement ?: @"": key ?: @"" } error:error];
	return plan != nil ? [ORMQueryOData requestForPlan:plan model:model error:error] : nil;
}

- (ORMQueryOData *)rowsRequestOfRepeat:(NSString *)name
                              linkedTo:(NSString *)key
                                 model:(NSManagedObjectModel *)model
                                 error:(NSError **)error
{
	ORMForm *repeat = [self repeatNamed:name];
	ORMQueryPlan *plan = [repeat.readPlan planBinding:@{ repeat.linkElement ?: @"" : key ?: @"" } error:error];
	return plan != nil ? [ORMQueryOData requestForPlan:plan model:model error:error] : nil;
}

- (ORMQueryOData *)identifyRequestNamed:(NSString *)name
                                 values:(NSDictionary<NSString *, id> *)values
                                  model:(NSManagedObjectModel *)model
                                  error:(NSError **)error
{
	ORMQueryPlan *plan = [self identifyPlanNamed:name values:values error:error];
	return plan != nil ? [ORMQueryOData requestForPlan:plan model:model error:error] : nil;
}

- (ORMQueryOData *)choicesRequestNamed:(NSString *)name
                                values:(NSDictionary<NSString *, id> *)values
                                 model:(NSManagedObjectModel *)model
                                 error:(NSError **)error
{
	ORMQueryPlan *plan = [self choicesPlanNamed:name values:values error:error];
	return plan != nil ? [ORMQueryOData requestForPlan:plan model:model error:error] : nil;
}

- (ORMFormRequest *)saveRequestFor:(NSDictionary<NSString *, id> *)instance
                          original:(NSDictionary<NSString *, id> *)original
                              etag:(NSString *)etag
                             model:(NSManagedObjectModel *)model
                             error:(NSError **)error
{
	NSEntityDescription *entity = [[model entitiesByName] objectForKey:self.entityName];
	if (entity == nil) {
		if (error != NULL) {
			*error = ORMFormError([NSString stringWithFormat:@"The model has no %@.", self.entityName]);
		}
		return nil;
	}
	ODataPropertyMapper *mapper = [[ODataPropertyMapper alloc] init];
	ODataValueCoder *coder = mapper.values ?: [[ODataValueCoder alloc] init];
	NSString *keyText = [instance objectForKey:self.keyElement ?: @""] ?: @"";
	BOOL isNew = original == nil || [keyText length] == 0;
	NSMutableDictionary *body = [NSMutableDictionary dictionary];
	NSString *problem = nil;
	NSAttributeDescription *keyAttribute = [[entity attributesByName] objectForKey:self.keyElement ?: @""];
	id key = ORMFormValue(keyText, keyAttribute, &problem);
	/* A new object with no key: one made here where the key is a UUID or
	 * text (the service makes only whole numbers), read back from the
	 * service's answer. */
	if (isNew && key == nil && [keyText length] == 0) {
		key = ORMFormMadeKey(keyAttribute);
	}
	if (isNew && key != nil) {
		[body setObject:[coder JSONForCoreDataValue:key attribute:keyAttribute] forKey:[mapper propertyForAttribute:keyAttribute]];
	}
	/* Of the subtype chosen (a Trip among the events): its properties. */
	ORMFormElement *kind = [self subtypeElement];
	NSString *chosen = kind != nil ? [[instance objectForKey:kind.name] description] : nil;
	NSEntityDescription *subentity = [chosen length] > 0 ? [[model entitiesByName] objectForKey:chosen] : nil;
	NSEntityDescription *objectEntity = subentity != nil && [subentity isKindOfEntity:entity] ? subentity : entity;
	/* One type of several in its set (a FillUp among the Records): named, so
	 * that the service knows whose properties these are. */
	NSString *type = [mapper entityIsDerivedInItsSet:objectEntity] ? [mapper qualifiedTypeForEntity:objectEntity] : nil;
	if (type != nil) {
		[body setObject:[@"#" stringByAppendingString:type] forKey:@"@odata.type"];
	}
	/* The anchor's own; an owned object's nested in it (a deep insert, a
	 * deep update), outer ones first, each where anything of it is sent. */
	NSMutableDictionary<NSString *, NSMutableDictionary *> *bodies = [NSMutableDictionary dictionaryWithObject:body forKey:@""];
	NSMutableDictionary<NSString *, NSEntityDescription *> *entities = [NSMutableDictionary dictionaryWithObject:objectEntity forKey:@""];
	for (NSDictionary *group in [self groups]) {
		NSArray *path = [group objectForKey:@"path"];
		NSString *above = [path count] > 1 ? [[path subarrayWithRange:NSMakeRange(0, [path count] - 1)] componentsJoinedByString:@"/"] : @"";
		NSRelationshipDescription *relationship = [[[entities objectForKey:above] relationshipsByName] objectForKey:[path lastObject]];
		if (relationship != nil && [group objectForKey:@"name"] != nil) {
			[bodies setObject:[NSMutableDictionary dictionary] forKey:[group objectForKey:@"name"]];
			[entities setObject:[relationship destinationEntity] forKey:[group objectForKey:@"name"]];
		}
	}
	for (ORMFormElement *element in self.elements) {
		NSString *text = [instance objectForKey:element.name] ?: @"";
		/* New: what it has; changed: what differs, an emptied one as null. */
		NSEntityDescription *part = element.subtype != nil ? [[model entitiesByName] objectForKey:element.subtype] : nil;
		if (!element.written || element == kind || (element.subtype != nil && (part == nil || ![objectEntity isKindOfEntity:part]))
		    || (isNew && [text length] == 0) || (!isNew && [text isEqualToString:[original objectForKey:element.name] ?: @""])) {
			continue;
		}
		NSMutableDictionary *into = [bodies objectForKey:element.group ?: @""];
		NSEntityDescription *of = [entities objectForKey:element.group ?: @""];
		NSString *property = [element.path lastObject] ?: element.name;
		if (into == nil) {
			problem = [NSString stringWithFormat:@"%@ has no %@.", self.entityName, element.group];
			break;
		}
		if (element.many) {
			/* A set of choices: new, each object bound; changed, a delta of
			 * those picked and those no longer. */
			NSRelationshipDescription *relationship = [[of relationshipsByName] objectForKey:property];
			NSEntityDescription *destination = [relationship destinationEntity];
			NSAttributeDescription *destinationKey = [[destination attributesByName] objectForKey:element.keyName ?: @""];
			if (relationship == nil || ![relationship isToMany]) {
				problem = [NSString stringWithFormat:@"%@ has no %@.", [of name], property];
				break;
			}
			NSArray *now = ORMFormKeysOf(text);
			NSArray *had = isNew ? @[] : ORMFormKeysOf([[original objectForKey:element.name] description]);
			NSMutableArray *bound = [NSMutableArray array];
			NSMutableArray *delta = [NSMutableArray array];
			for (NSString *key in [now arrayByAddingObjectsFromArray:had]) {
				id typed = ORMFormValue(key, destinationKey, &problem);
				if (problem != nil) {
					break;
				}
				NSString *path = [NSString stringWithFormat:@"%@(%@)", [mapper entitySetForEntity:destination],
				                                              [coder literalForValue:typed attribute:destinationKey]];
				BOOL picked = [now containsObject:key], was = [had containsObject:key];
				if (isNew && picked) {
					[bound addObject:path];
				} else if (picked && !was) {
					[delta addObject:@{ @"@id" : path }];
				} else if (!picked && was) {
					[delta addObject:@{ @"@removed" : @{ @"reason" : @"changed" }, @"@id" : path }];
				}
			}
			if (problem != nil) {
				break;
			}
			NSString *wire = [mapper propertyForRelationship:relationship];
			if (isNew) {
				[into setObject:bound forKey:[wire stringByAppendingString:@"@odata.bind"]];
			} else if ([delta count] > 0) {
				[into setObject:delta forKey:[wire stringByAppendingString:@"@delta"]];
			}
			continue;
		}
		if ([element.kind isEqualToString:@"reference"]) {
			NSRelationshipDescription *relationship = [[of relationshipsByName] objectForKey:property];
			NSEntityDescription *destination = [relationship destinationEntity];
			NSAttributeDescription *destinationKey = [[destination attributesByName] objectForKey:element.keyName ?: @""];
			id typed = ORMFormValue(text, destinationKey, &problem);
			if (relationship == nil || problem != nil) {
				problem = problem ?: [NSString stringWithFormat:@"%@ has no %@.", [of name], property];
				break;
			}
			NSString *bind = [[mapper propertyForRelationship:relationship] stringByAppendingString:@"@odata.bind"];
			[into setObject:typed != nil ? [NSString stringWithFormat:@"%@(%@)", [mapper entitySetForEntity:destination],
			                                                         [coder literalForValue:typed attribute:destinationKey]]
			                             : [NSNull null]
			         forKey:bind];
			continue;
		}
		NSAttributeDescription *attribute = [[of attributesByName] objectForKey:property];
		id typed = ORMFormValue(text, attribute, &problem);
		if (attribute == nil || problem != nil) {
			problem = problem ?: [NSString stringWithFormat:@"%@ has no %@.", [of name], property];
			break;
		}
		[into setObject:typed != nil ? [coder JSONForCoreDataValue:typed attribute:attribute] : [NSNull null]
		         forKey:[mapper propertyForAttribute:attribute]];
	}
	/* Each repeat's rows under its navigation property, in the body of what
	 * they are of (the anchor, an owned object). */
	for (NSString *name in [self repeatNames]) {
		ORMForm *repeat = [self repeatNamed:name];
		NSArray *rows = [[instance objectForKey:name] isKindOfClass:[NSArray class]] ? [instance objectForKey:name] : nil;
		NSEntityDescription *part = repeat.subtype != nil ? [[model entitiesByName] objectForKey:repeat.subtype] : nil;
		if (repeat.isList || rows == nil || problem != nil || (repeat.subtype != nil && (part == nil || ![objectEntity isKindOfEntity:part]))) {
			continue;
		}
		NSString *within = repeat.sourceGroup ?: @"";
		NSRelationshipDescription *relationship = [[[entities objectForKey:within] relationshipsByName]
			objectForKey:[[name componentsSeparatedByString:@"/"] lastObject]];
		NSMutableDictionary *into = [bodies objectForKey:within];
		if (relationship == nil || into == nil) {
			problem = [NSString stringWithFormat:@"%@ has no %@.", self.entityName, name];
			break;
		}
		NSArray *was = isNew || ![[original objectForKey:name] isKindOfClass:[NSArray class]] ? @[] : [original objectForKey:name];
		NSArray *sent = [repeat rowBodiesOf:rows was:was model:model new:isNew error:error];
		if (sent == nil) {
			return nil;
		}
		if (isNew) {
			[into setObject:sent forKey:[mapper propertyForRelationship:relationship]];
		} else if ([sent count] > 0) {
			[into setObject:sent forKey:[[mapper propertyForRelationship:relationship] stringByAppendingString:@"@delta"]];
		}
	}
	/* Inner ones into outer ones, the innermost first. */
	for (NSDictionary *group in [[self groups] reverseObjectEnumerator]) {
		NSString *name = [group objectForKey:@"name"];
		NSArray *path = [group objectForKey:@"path"];
		NSString *above = [path count] > 1 ? [[path subarrayWithRange:NSMakeRange(0, [path count] - 1)] componentsJoinedByString:@"/"] : @"";
		NSMutableDictionary *inner = name != nil ? [bodies objectForKey:name] : nil;
		NSRelationshipDescription *relationship = [[[entities objectForKey:above] relationshipsByName] objectForKey:[path lastObject]];
		if ([inner count] > 0 && relationship != nil) {
			[[bodies objectForKey:above] setObject:inner forKey:[mapper propertyForRelationship:relationship]];
		}
	}
	if (problem != nil) {
		if (error != NULL) {
			*error = ORMFormError(problem);
		}
		return nil;
	}
	ORMFormRequest *request = [[ORMFormRequest alloc] init];
	NSString *set = [mapper entitySetForEntity:entity];
	request.method = isNew ? @"POST" : @"PATCH";
	request.path = isNew ? set : [NSString stringWithFormat:@"%@(%@)", set, [coder literalForValue:key attribute:keyAttribute]];
	NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithObject:@"application/json" forKey:@"Content-Type"];
	if (!isNew && [etag length] > 0) {
		[headers setObject:etag forKey:@"If-Match"];
	}
	request.headers = headers;
	request.body = body;
	return request;
}

- (ORMFormRequest *)actionRequestFor:(NSDictionary<NSString *, id> *)instance
                               model:(NSManagedObjectModel *)model
                               error:(NSError **)error
{
	if (self.action == nil) {
		if (error != NULL) {
			*error = ORMFormError([NSString stringWithFormat:@"%@ is submitted to no action.", self.name ?: @"The form"]);
		}
		return nil;
	}
	ORMFormRequest *whole = [self saveRequestFor:instance original:nil etag:nil model:model error:error];
	if (whole == nil) {
		return nil;
	}
	ORMFormRequest *request = [[ORMFormRequest alloc] init];
	request.method = @"POST";
	request.path = self.action;
	request.headers = @{ @"Content-Type" : @"application/json" };
	request.body = @{ self.entityName : whole.body };
	return request;
}

/* A repeat's rows as the service is sent them: in a deep insert, each;
 * in a deep update's delta, each new one (given a key where the key is a
 * UUID or text), each changed one with its key and what differs, and each
 * the rows no longer have, removed as deleted. */
- (NSArray *)rowBodiesOf:(NSArray *)rows was:(NSArray *)was model:(NSManagedObjectModel *)model new:(BOOL)allNew error:(NSError **)error
{
	NSEntityDescription *entity = [[model entitiesByName] objectForKey:self.entityName];
	NSAttributeDescription *keyAttribute = [[entity attributesByName] objectForKey:self.keyElement ?: @""];
	ODataPropertyMapper *mapper = [[ODataPropertyMapper alloc] init];
	ODataValueCoder *coder = mapper.values ?: [[ODataValueCoder alloc] init];
	NSMutableDictionary *before = [NSMutableDictionary dictionary];
	for (NSDictionary *row in was) {
		NSString *key = [[row objectForKey:self.keyElement ?: @""] description];
		if ([key length] > 0) {
			[before setObject:row forKey:key];
		}
	}
	NSMutableArray *sent = [NSMutableArray array];
	NSMutableSet *kept = [NSMutableSet set];
	for (NSDictionary *each in rows) {
		NSMutableDictionary *row = [each mutableCopy];
		NSString *key = [[row objectForKey:self.keyElement ?: @""] description];
		NSDictionary *original = [key length] > 0 && !allNew ? [before objectForKey:key] : nil;
		if ([key length] == 0 && ([keyAttribute attributeType] == NSUUIDAttributeType || [keyAttribute attributeType] == NSStringAttributeType)) {
			[row setObject:[[NSUUID UUID] UUIDString] forKey:self.keyElement];
		}
		if (original != nil) {
			[kept addObject:key];
		}
		ORMFormRequest *request = [self saveRequestFor:row original:original etag:nil model:model error:error];
		if (request == nil) {
			return nil;
		}
		NSMutableDictionary *body = [request.body mutableCopy];
		if (original != nil) {
			/* Changed: named by its key; unchanged, not sent. */
			if ([body count] == 0) {
				continue;
			}
			NSString *problem = nil;
			id typed = ORMFormValue(key, keyAttribute, &problem);
			if (typed != nil) {
				[body setObject:[coder JSONForCoreDataValue:typed attribute:keyAttribute] forKey:[mapper propertyForAttribute:keyAttribute]];
			}
		}
		[sent addObject:body];
	}
	for (NSString *key in before) {
		if ([kept containsObject:key]) {
			continue;
		}
		NSString *problem = nil;
		id typed = ORMFormValue(key, keyAttribute, &problem);
		NSString *literal = typed != nil ? [coder literalForValue:typed attribute:keyAttribute] : key;
		[sent addObject:@{ @"@removed" : @{ @"reason" : @"deleted" },
		                   @"@id" : [NSString stringWithFormat:@"%@(%@)", [mapper entitySetForEntity:entity], literal] }];
	}
	return sent;
}

- (NSDictionary<NSString *, NSString *> *)elementErrorsOfResponse:(NSData *)body model:(NSManagedObjectModel *)model
{
	id json = body != nil ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
	NSDictionary *error = [json isKindOfClass:[NSDictionary class]] ? [json objectForKey:@"error"] : nil;
	if (![error isKindOfClass:[NSDictionary class]]) {
		return @{ @"": @"The service refused the form." };
	}
	NSEntityDescription *entity = [[model entitiesByName] objectForKey:self.entityName];
	ODataPropertyMapper *mapper = [[ODataPropertyMapper alloc] init];
	NSMutableDictionary *errors = [NSMutableDictionary dictionary];
	NSArray *details = [[error objectForKey:@"details"] isKindOfClass:[NSArray class]] ? [error objectForKey:@"details"] : @[];
	/* The error's own message, where no detail names a target. */
	NSArray *each = [details count] > 0 ? details : @[ error ];
	for (NSDictionary *one in each) {
		if (![one isKindOfClass:[NSDictionary class]]) {
			continue;
		}
		NSString *target = [[one objectForKey:@"target"] isKindOfClass:[NSString class]] ? [one objectForKey:@"target"] : nil;
		NSString *wire = [[target componentsSeparatedByString:@"/"] firstObject];
		NSPropertyDescription *property = wire != nil && entity != nil ? [mapper propertyForWireName:wire entity:entity] : nil;
		NSString *name = property != nil && [self elementNamed:[property name]] != nil ? [property name] : @"";
		NSString *message = [[one objectForKey:@"message"] isKindOfClass:[NSString class]] ? [one objectForKey:@"message"] : @"";
		NSString *said = [errors objectForKey:name];
		[errors setObject:said != nil ? [NSString stringWithFormat:@"%@ %@", said, message] : message forKey:name];
	}
	return errors;
}

@end
