/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import <CoreData/CoreData.h>
#import "ORMForm.h"

/* What ORMForm's parts share and an app does not see: the contract
 * (ORMForm.m), its store side (ORMForm+Store.m), its service side
 * (ORMForm+Service.m) and values as the instance has them
 * (ORMFormValues.m). Not installed. */

NSError *ORMFormError(NSString *text);

/* A value as the instance holds it: an object by its key's value, a date
 * as xsd's dateTime (date), a flag "true" or "false", a number as written;
 * "" for none. */
NSString *ORMFormText(id value, NSString *schemaType, NSString *keyName);

/* A set of choices' keys as its element holds them: in order, space
 * separated; and its text as the keys, none for "". */
NSString *ORMFormKeysText(NSArray<NSString *> *keys);
NSArray<NSString *> *ORMFormKeysOf(NSString *text);

/* The text as a decimal number, all of it ("12.50", "-3", ".5", "1e3",
 * spaces around it); nil where it is not one ("12abc", "-", "1e", "1,5"). */
NSDecimalNumber *ORMFormDecimal(NSString *text);

/* The instance's text as the attribute's value: nil for "", and why not
 * where it is no value of the attribute's type; the text itself where there
 * is no attribute, or it is of a type kept as text. */
id ORMFormValue(NSString *text, NSAttributeDescription *attribute, NSString **problem);

/* A new object's key, made where the key is a UUID or text: a new UUID
 * (its text for text); nil for a key of another type, which is the store's
 * or the service's to make. */
id ORMFormMadeKey(NSAttributeDescription *attribute);

@interface ORMForm (ORMFormPrivate)
/* A repeat's: the element of the form it is in that its rows are linked to
 * (nil: the anchor's key), and the owned object's group they are written
 * into (nil: the anchor). */
@property (nonatomic, readonly, copy) NSString *sourceElement;
@property (nonatomic, readonly, copy) NSString *sourceGroup;

/* The element that says which of its subtypes the object is; nil for a
 * form with no subtype parts. */
- (ORMFormElement *)subtypeElement;
/* Whether nothing that finds the reference is entered. */
- (BOOL)noneIdentifying:(NSString *)name in:(NSDictionary<NSString *, id> *)values;

/* What a session's anchors' refusals are said under (ORMFormSource.h):
 * the first form's by its elements, each other's by its name before them
 * ("NewSupplier/"); each after the prefix given ("2/" for the third of
 * several sessions saved together). */
+ (NSArray<NSString *> *)errorPrefixesOf:(NSArray<ORMForm *> *)forms after:(NSString *)prefix;

/* What the error says, in the app's words where it is of a rule they say. */
- (NSString *)messageOf:(NSError *)error;
/* Where what an error says is said: an element's name, "" for the form. */
- (NSString *)elementOfError:(NSError *)error;
- (void)addErrorsOf:(NSError *)one to:(NSMutableDictionary<NSString *, NSString *> *)errors;
@end
