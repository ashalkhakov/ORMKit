/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORM2Document.h"
#import <UDCodeKit/UDFileSystemProvider.h>
#import "ORMEditor.h"
#import "ORMXML.h"

@implementation ORM2Document
{
	id<UDFileSystemProvider> _provider;
	NSUndoManager *_undoManager;
	/* The editor and its version when it was read or saved. */
	ORMEditor *_savedEditor;
	NSUInteger _savedVersion;
}

+ (NSArray<NSURL *> *)modelURLsInFolder:(NSURL *)folderURL
{
	NSMutableArray<NSURL *> *models = [NSMutableArray array];
	NSDirectoryEnumerator *files = [[NSFileManager defaultManager] enumeratorAtURL:folderURL
	                                                    includingPropertiesForKeys:nil
	                                                                       options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
	                                                                  errorHandler:nil];
	for (NSURL *file in files) {
		if ([[file pathExtension] caseInsensitiveCompare:@"orm"] == NSOrderedSame) {
			[models addObject:file];
		}
	}
	[models sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
		return [[a path] localizedStandardCompare:[b path]];
	}];
	return models;
}

+ (ORMEditor *)editorOfData:(NSData *)data undoManager:(NSUndoManager *)undoManager problem:(NSString **)problem
{
	NSString *reason = nil;
	NSXMLDocument *xml = data != nil ? ORMParseDocument(data, &reason) : nil;
	ORMModel *model = xml != nil ? [ORMModel modelOfDocument:xml reason:&reason] : nil;
	if (model == nil) {
		if (problem != NULL) {
			*problem = [NSString stringWithFormat:@"This is not an ORM model that can be shown: %@", reason ?: @"it cannot be read."];
		}
		return nil;
	}
	ORMEditor *editor = [[ORMEditor alloc] initWithDocument:xml undoManager:undoManager];
	if ([model.diagrams count] == 0 && [xml rootElement] != model.modelElement) {
		[undoManager disableUndoRegistration];
		NSString *diagram = [editor.diagramEditor addDiagramNamed:model.name];
		for (ORMObjectType *type in [editor.model visibleObjectTypes]) {
			[editor.diagramEditor placeElement:type.identifier onDiagram:diagram at:ORMAutomaticPlacement];
		}
		for (ORMFactType *fact in [editor.model ordinaryFactTypes]) {
			[editor.diagramEditor placeElement:fact.identifier onDiagram:diagram at:ORMAutomaticPlacement];
		}
		[editor.diagramEditor arrangeDiagram:diagram];
		[undoManager enableUndoRegistration];
	}
	return editor;
}

- (instancetype)initWithURL:(NSURL *)url fileSystemProvider:(id<UDFileSystemProvider>)provider problem:(NSString **)problem
{
	if ((self = [super init])) {
		_URL = [url copy];
		_provider = provider;
		_undoManager = [[NSUndoManager alloc] init];
		NSError *error = nil;
		NSData *data = [self contentsError:&error];
		ORMEditor *editor = data != nil ? [ORM2Document editorOfData:data undoManager:_undoManager problem:problem] : nil;
		if (editor == nil) {
			if (data == nil && problem != NULL) {
				*problem = [error localizedDescription];
			}
			return nil;
		}
		[self takeEditor:editor];
		[self markSaved];
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSUndoManager *)undoManager
{
	return _undoManager;
}

#pragma mark The file

- (NSData *)contentsError:(NSError **)error
{
	if (_provider != nil) {
		return [_provider contentsOfURL:_URL error:error];
	}
	return [NSData dataWithContentsOfURL:_URL options:0 error:error];
}

- (BOOL)writeTo:(NSURL *)url error:(NSError **)error
{
	NSData *data = [_editor dataForSaving];
	if (_provider != nil && [url isEqual:_URL]) {
		return [_provider writeContents:data toURL:url error:error];
	}
	return [data writeToURL:url options:NSDataWritingAtomic error:error];
}

#pragma mark Its editor

- (void)changed
{
	[[NSNotificationCenter defaultCenter] postNotificationName:UDCustomDocumentDidChangeNotification object:self];
}

- (void)editorDidChange:(NSNotification *)notification
{
	(void)notification;
	[self changed];
}

- (void)takeEditor:(ORMEditor *)editor
{
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	if (_editor != nil) {
		[center removeObserver:self name:ORMEditorDidChangeNotification object:_editor];
	}
	_editor = editor;
	[center addObserver:self selector:@selector(editorDidChange:) name:ORMEditorDidChangeNotification object:editor];
}

/* The editor made another, as a step: undone, the one before. */
- (void)replaceEditorWith:(ORMEditor *)editor
{
	[[_undoManager prepareWithInvocationTarget:self] replaceEditorWith:_editor];
	[self takeEditor:editor];
	[self changed];
}

- (void)markSaved
{
	_savedEditor = _editor;
	_savedVersion = _editor.version;
}

#pragma mark UDCustomDocument

- (BOOL)isEdited
{
	return _editor != _savedEditor || _editor.version != _savedVersion;
}

- (BOOL)saveCustomDocument:(NSError **)error
{
	if (![self writeTo:_URL error:error]) {
		return NO;
	}
	[self markSaved];
	[self changed];
	return YES;
}

- (BOOL)saveCustomDocumentAsURL:(NSURL *)url error:(NSError **)error
{
	if (![self writeTo:url error:error]) {
		return NO;
	}
	_URL = [url copy];
	_provider = nil;
	[self markSaved];
	[self changed];
	return YES;
}

- (BOOL)revertCustomDocument:(NSError **)error
{
	NSData *data = [self contentsError:error];
	NSString *problem = nil;
	ORMEditor *editor = data != nil ? [ORM2Document editorOfData:data undoManager:_undoManager problem:&problem] : nil;
	if (editor == nil) {
		if (data != nil && error != NULL) {
			*error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
			                         userInfo:@{ NSLocalizedDescriptionKey: problem }];
		}
		return NO;
	}
	[_undoManager removeAllActions];
	[self takeEditor:editor];
	[self markSaved];
	[self changed];
	return YES;
}

/* The bytes it would save, as text; without a byte order mark, which the
 * text of a file does not show. */
- (NSString *)textOfDocument
{
	NSString *text = [[NSString alloc] initWithData:[_editor dataForSaving] encoding:NSUTF8StringEncoding];
	if ([text hasPrefix:@"﻿"]) {
		text = [text substringFromIndex:1];
	}
	return text;
}

- (BOOL)applyText:(NSString *)text error:(NSError **)error
{
	NSString *problem = nil;
	ORMEditor *editor = [ORM2Document editorOfData:[text dataUsingEncoding:NSUTF8StringEncoding] undoManager:_undoManager
	                                       problem:&problem];
	if (editor == nil) {
		if (error != NULL) {
			*error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
			                         userInfo:@{ NSLocalizedDescriptionKey: problem }];
		}
		return NO;
	}
	[self replaceEditorWith:editor];
	return YES;
}

- (void)closeCustomDocument
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[_undoManager removeAllActions];
}

@end
