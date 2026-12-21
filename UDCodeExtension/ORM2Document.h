/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import <Foundation/Foundation.h>
#import <UDCodeKit/UDCustomDocument.h>

@class ORMEditor;
@protocol UDFileSystemProvider;

/* An .orm file open in UDCode, as its model (UDCustomDocument): read once
 * into an editor on the document's undo manager, so undo and redo put back
 * the model's objects; written as XML only when its text is asked for (a
 * text tab of it) or it is saved. Text typed in its text tab becomes its
 * model, as one step. */
@interface ORM2Document : NSObject <UDCustomDocument>

/* The .orm files in the folder and its folders (hidden ones and packages
 * not looked in), by their path. */
+ (NSArray<NSURL *> *)modelURLsInFolder:(NSURL *)folderURL;

/* The editor of a model's bytes, on the undo manager; a model NORMA saved
 * without a diagram given one to draw on, as no step. nil, and why, when
 * they are no model. */
+ (ORMEditor *)editorOfData:(NSData *)data undoManager:(NSUndoManager *)undoManager problem:(NSString **)problem;

/* The model at the URL, a file's or the provider's; nil, and why, when
 * what is there is no model. */
- (instancetype)initWithURL:(NSURL *)url fileSystemProvider:(id<UDFileSystemProvider>)provider problem:(NSString **)problem;

@property (nonatomic, readonly, copy) NSURL *URL;
/* The editor of its model: another once text is applied or it is
 * reverted (UDCustomDocumentDidChangeNotification). */
@property (nonatomic, readonly, strong) ORMEditor *editor;

@end
