/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMFormPrivate.h"
#import <CoreData/CoreData.h>

NSError *
ORMFormError(NSString *text)
{
	return [NSError errorWithDomain:ORMFormErrorDomain code:1 userInfo:@{ NSLocalizedDescriptionKey: text }];
}

/* xsd's lexical forms of a date, in UTC. */
static NSDateFormatter *
ORMFormDateFormatter(NSString *format)
{
	NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
	[formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
	[formatter setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
	[formatter setDateFormat:format];
	return formatter;
}

/* A value as the instance holds it: an object by its key's value, a date
 * as xsd's dateTime (date), a flag "true" or "false", a number as written;
 * "" for none. */
NSString *
ORMFormText(id value, NSString *schemaType, NSString *keyName)
{
	if (value == nil || value == [NSNull null]) {
		return @"";
	}
	if ([value isKindOfClass:[NSManagedObject class]]) {
		return keyName != nil ? ORMFormText([value valueForKey:keyName], nil, nil) : @"";
	}
	if ([value isKindOfClass:[NSArray class]]) {
		return ORMFormText([value firstObject], schemaType, keyName);
	}
	if ([value isKindOfClass:[NSDate class]]) {
		return [ORMFormDateFormatter([schemaType isEqualToString:@"xsd:date"] ? @"yyyy-MM-dd" : @"yyyy-MM-dd'T'HH:mm:ss'Z'")
		           stringFromDate:value];
	}
	if ([value isKindOfClass:[NSNumber class]] && [schemaType isEqualToString:@"xsd:boolean"]) {
		return [value boolValue] ? @"true" : @"false";
	}
	if ([value isKindOfClass:[NSNumber class]]) {
		return [value stringValue];
	}
	if ([value isKindOfClass:[NSUUID class]]) {
		return [value UUIDString];
	}
	return [value isKindOfClass:[NSString class]] ? value : [value description];
}

/* A set of choices' keys as its element holds them: in order, space
 * separated; and its text as the keys, none for "". */
NSString *
ORMFormKeysText(NSArray<NSString *> *keys)
{
	return [[keys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

NSArray<NSString *> *
ORMFormKeysOf(NSString *text)
{
	NSMutableArray *keys = [NSMutableArray array];
	for (NSString *each in [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
		if ([each length] > 0 && ![keys containsObject:each]) {
			[keys addObject:each];
		}
	}
	return [keys sortedArrayUsingSelector:@selector(compare:)];
}

/* Whether the text is a decimal and nothing else: a sign, digits with at
 * most one point among or before them, an exponent with digits; spaces
 * around. A scanner takes "-" for 0 and "1e" for 1. */
static BOOL
ORMFormIsDecimalText(NSString *text)
{
	NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSUInteger length = [trimmed length], at = 0, digits = 0;
	if (at < length && ([trimmed characterAtIndex:at] == '+' || [trimmed characterAtIndex:at] == '-')) {
		at++;
	}
	for (BOOL point = NO; at < length; at++) {
		unichar c = [trimmed characterAtIndex:at];
		if (c >= '0' && c <= '9') {
			digits++;
		} else if (c == '.' && !point) {
			point = YES;
		} else {
			break;
		}
	}
	if (digits == 0) {
		return NO;
	}
	if (at < length && ([trimmed characterAtIndex:at] == 'e' || [trimmed characterAtIndex:at] == 'E')) {
		at++;
		if (at < length && ([trimmed characterAtIndex:at] == '+' || [trimmed characterAtIndex:at] == '-')) {
			at++;
		}
		NSUInteger exponent = at;
		while (at < length && [trimmed characterAtIndex:at] >= '0' && [trimmed characterAtIndex:at] <= '9') {
			at++;
		}
		if (at == exponent) {
			return NO;
		}
	}
	return at == length;
}

NSDecimalNumber *
ORMFormDecimal(NSString *text)
{
	if (!ORMFormIsDecimalText(text)) {
		return nil;
	}
	NSScanner *scanner = [NSScanner scannerWithString:text];
	NSDecimal decimal;
	if (![scanner scanDecimal:&decimal] || ![scanner isAtEnd] || NSDecimalIsNotANumber(&decimal)) {
		return nil;
	}
	return [NSDecimalNumber decimalNumberWithDecimal:decimal];
}

/* A new object's key, made where the key is a UUID or text: a new UUID
 * (its text for text); nil for a key of another type, which is the store's
 * or the service's to make. */
id
ORMFormMadeKey(NSAttributeDescription *attribute)
{
	switch ([attribute attributeType]) {
	case NSStringAttributeType:
		return [[NSUUID UUID] UUIDString];
	case NSUUIDAttributeType:
		return [NSUUID UUID];
	default:
		return nil;
	}
}

/* The instance's text as the attribute's value: nil for "", and why not
 * where it is no value of the attribute's type; the text itself where there
 * is no attribute, or it is of a type kept as text. */
id
ORMFormValue(NSString *text, NSAttributeDescription *attribute, NSString **problem)
{
	if ([text length] == 0) {
		return nil;
	}
	NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSScanner *scanner = [NSScanner scannerWithString:trimmed];
	switch ([attribute attributeType]) {
	case NSInteger16AttributeType:
	case NSInteger32AttributeType:
	case NSInteger64AttributeType: {
		long long number = 0;
		if ([scanner scanLongLong:&number] && [scanner isAtEnd]) {
			return [NSNumber numberWithLongLong:number];
		}
		*problem = @"Not a whole number.";
		return nil;
	}
	case NSDecimalAttributeType: {
		NSDecimalNumber *number = ORMFormDecimal(trimmed);
		if (number == nil) {
			*problem = @"Not a number.";
		}
		return number;
	}
	case NSDoubleAttributeType:
	case NSFloatAttributeType: {
		double number = 0;
		if ([scanner scanDouble:&number] && [scanner isAtEnd]) {
			return [NSNumber numberWithDouble:number];
		}
		*problem = @"Not a number.";
		return nil;
	}
	case NSBooleanAttributeType:
		if ([trimmed isEqualToString:@"true"] || [trimmed isEqualToString:@"1"]) {
			return [NSNumber numberWithBool:YES];
		}
		if ([trimmed isEqualToString:@"false"] || [trimmed isEqualToString:@"0"]) {
			return [NSNumber numberWithBool:NO];
		}
		*problem = @"Neither true nor false.";
		return nil;
	case NSUUIDAttributeType: {
		NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:trimmed];
		if (uuid == nil) {
			*problem = @"Not a UUID.";
		}
		return uuid;
	}
	case NSDateAttributeType:
		for (NSString *format in @[ @"yyyy-MM-dd'T'HH:mm:ssXXXXX", @"yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", @"yyyy-MM-dd'T'HH:mm:ss",
		                            @"yyyy-MM-dd'T'HH:mm", @"yyyy-MM-dd" ]) {
			NSDate *date = [ORMFormDateFormatter(format) dateFromString:trimmed];
			if (date != nil) {
				return date;
			}
		}
		*problem = @"Not a date.";
		return nil;
	default:
		return text;
	}
}
