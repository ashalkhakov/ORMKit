/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORM2Extension.h"
#import <UDCodeKit/UDCodeDocument.h>
#import <UDCodeKit/UDLanguageMode.h>
#import "ORM2Document.h"
#import "ORM2EditorViewController.h"
#import "ORM2FlowEditorViewController.h"
#import "ORMModelViewController.h"

@implementation ORM2Extension

- (void)extensionDidLoad:(NSBundle *)bundle
{
	(void)bundle;
}

- (void)extensionWillUnload:(NSBundle *)bundle
{
	(void)bundle;
}

/* The mode's grammar is the XML mode's (LanguageInfo.plist's grammarOf). */
- (const void *)languageFuncForIdentifier:(NSString *)identifier
{
	(void)identifier;
	return NULL;
}

/* An .orm file's model; nil, its text, when it is no model (its tab says
 * why). */
- (id<UDCustomDocument>)workbench:(id<UDWorkbench>)workbench
          openCustomDocumentAtURL:(NSURL *)url
               fileSystemProvider:(id<UDFileSystemProvider>)provider
                            error:(NSError *__autoreleasing *)outError
{
	(void)workbench;
	(void)outError;
	if ([[url pathExtension] caseInsensitiveCompare:@"orm"] != NSOrderedSame) {
		return nil;
	}
	return [[ORM2Document alloc] initWithURL:url fileSystemProvider:provider problem:NULL];
}

- (NSViewController *)workbench:(id<UDWorkbench>)workbench editorForDocument:(UDCodeDocument *)document
{
	NSString *mode = document.languageMode.identifier;
	if ([mode isEqualToString:@"ormflow"]) {
		return [[ORM2FlowEditorViewController alloc] initWithDocument:document workbench:workbench];
	}
	if (![mode isEqualToString:@"orm"] && ![document.customDocument isKindOfClass:[ORM2Document class]]) {
		return nil;
	}
	return [[ORM2EditorViewController alloc] initWithDocument:document workbench:workbench];
}

/* ORMDesignerKit's menus, as ORMDesigner's menu bar has them: their items
 * go to the first responder, which in an ORM2 tab is its editor; elsewhere
 * nothing takes them, and they are dimmed. */
- (NSArray<NSMenuItem *> *)editorMenuItemsForWorkbench:(id<UDWorkbench>)workbench
{
	(void)workbench;
	return [ORMModelViewController modelMenuItems];
}

@end
