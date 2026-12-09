/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMEditor.h"
#import "ORMObjectTypeEditor.h"
#import "ORMFactTypeEditor.h"
#import "ORMConstraintEditor.h"
#import "ORMDiagramEditor.h"
#import "ORMElementEditor.h"
#import "ORMPopulationEditor.h"
#import "ORMModelPriv.h"
#import "ORMXML.h"

#define CORE ORMCoreNamespace
#define DIAGRAM ORMDiagramNamespace

/* What the editors share: the session's own document, worked on by every
 * editor of its parts. */
@interface ORMEditor ()

/* One undoable step (docs/MODEL.md): it changes the model's elements,
 * saying which before with -willChange: and after with -wrote: and
 * -deleted:, and the model is derived again and the elements written to
 * the document after it. Inside a group, or another change, it joins the
 * step being made. */
- (void)modelChange:(NSString *)name with:(void (^)(void))change;
/* An element of the model about to change: kept as it is, for undo and
 * for a refused step (-[ORMModel willChange:]). */
- (void)willChange:(ORMElement *)element;
/* An element a model change changed, to be written. */
- (void)wrote:(ORMElement *)element;
/* An element a model change took out of the model: its XML element goes. */
- (void)deleted:(ORMElement *)element;

/* "InternalUniquenessConstraint7": the prefix and the next number
 * (-[ORMModel nextNameWithPrefix:]). */
- (NSString *)nextName:(NSString *)prefix;
/* An object type name no object type has: the name, or the name and a
 * number. */
- (NSString *)uniqueObjectTypeName:(NSString *)name;

/* The ids' roles, refused with why when one is not a role. */
- (NSArray<ORMRole *> *)rolesWithIds:(NSArray<NSString *> *)roleIds reason:(NSString **)reason;

/* Whether readings get NORMA's <orm:ExpandedData>: as the file had it
 * when opened (older NORMA did not write it). */
@property (nonatomic, readonly) BOOL writesExpandedData;
/* Whether implied mandatory constraints are kept up: as the file had them
 * (older NORMA did not write them). */
@property (nonatomic, readonly) BOOL writesImpliedMandatories;

@end

/* NORMA's denormalized data (each object type's PlayedRoles, each fact
 * type's InternalConstraints, _IsMandatory, _Multiplicity, _Name,
 * _ReferenceMode, readings' ExpandedData, implied mandatories), worked
 * out from the XML as the version of NORMA that wrote the file keeps it:
 * in tests, a check that the writer, which keeps it from the model, left
 * nothing to do. */

@interface ORMNormalizer : NSObject
- (instancetype)initWithEditor:(ORMEditor *)editor;
/* The unary readings as a change starts: an implicit boolean value type is
 * renamed only when its reading was changed. */
- (void)rememberUnaryReadings;
/* NORMA's data kept up in the XML; YES when it changed what the model
 * reads and does not keep up itself (a derivation rule's words, from its
 * query). */
- (BOOL)normalize;
@end

@interface ORMDiagramEditor ()
/* Where a new shape for the element goes when no point is given: beside
 * the shapes it links to. */
- (NSPoint)placeFor:(NSString *)elementId onDiagram:(NSString *)diagramId;
/* Places what a new fact type needs on the diagram: the fact type, and
 * its players when not shown. */
- (void)showFactType:(NSString *)factTypeId onDiagram:(NSString *)diagramId at:(NSPoint)point;
/* Takes the shapes off their diagrams, inside a model change, with the
 * shapes placed on them. */
- (void)removeShapes:(NSArray<ORMShape *> *)shapes;
/* Inside a model change: the role's name shown on each fact type shape
 * of its fact type, above its box, as NORMA shows it; taken off when the
 * role has no name. */
- (void)showNameOfRole:(ORMRole *)role;
@end

/* Builders the editors share: each changes the model, inside a model change. */
@interface ORMObjectTypeEditor ()
/* In the model, inside a model change: a new object type (a value type
 * with its data type, an entity type with no reference mode yet); a value
 * type's or role's value constraint set to parsed ranges, or taken away. */
- (ORMObjectType *)newObjectTypeNamed:(NSString *)name kind:(ORMObjectTypeKind)kind dataType:(NSString *)typeName;
- (void)setRanges:(NSArray<NSDictionary *> *)parsed of:(ORMElement *)owner;
/* The reference mode value type's name for the entity type: "Person_id". */
- (NSString *)valueTypeNameFor:(NSString *)entity mode:(NSString *)mode kind:(ORMReferenceModeKind)kind;
/* Refuses a name another object type (but the one named) has, or none. */
- (BOOL)checkName:(NSString *)name except:(NSString *)elementId reason:(NSString **)reason;
@end

@interface ORMFactTypeEditor ()
/* Inside a model change: a new ordinary fact type
 * over the players, read as the reading says from its first roles (all,
 * or a unary's one). */
- (ORMFactType *)addFactWithPlayers:(NSArray<ORMObjectType *> *)players reading:(NSString *)reading;
/* A reading for the roles in this order, in the reading order for them,
 * made when the fact type has none. */
- (ORMReading *)addReading:(NSString *)text to:(ORMFactType *)fact roles:(NSArray<ORMRole *> *)roles;
/* A unary's implicit type renamed after its reading
 * (-[ORMFactType unaryReading]), as NORMA renames it, when that is no
 * longer what it was. */
- (void)renameImplicitBooleanOf:(ORMFactType *)fact was:(NSString *)was;
/* Inside a model change: the rule a derivation query writes, in words
 * only, made where the fact type has none (the words set only with a new
 * note); and taken away with the query, but for NORMA's own. */
- (void)setQueryRuleOf:(ORMFactType *)fact words:(NSString *)text;
- (void)removeQueryRuleOf:(ORMFactType *)fact;
@end

@interface ORMConstraintEditor ()
/* Inside a model change: an internal uniqueness constraint over the
 * roles, a simple mandatory on the role. */
- (ORMConstraint *)addInternalUniqueness:(NSArray<ORMRole *> *)roles;
- (ORMConstraint *)addSimpleMandatory:(ORMRole *)role;
/* NORMA's implied inclusive-or constraints of the object types kept up in
 * the model, as the normalizer keeps them in the XML; whether any changed.
 * The types in the model's order, those gone after. */
- (BOOL)keepImpliedMandatoriesOf:(NSArray<ORMObjectType *> *)types;
@end

@interface ORMModel (ORMImpliedMandatories)
/* The roles each object type's implied inclusive-or covers, by the
 * type's id: only the types that need one. */
- (NSDictionary<NSString *, NSArray<NSString *> *> *)impliedMandatoryRoles;
@end

@interface ORMObjectType (ORMImpliedMandatories)
/* NORMA's implied disjunctive mandatory constraints: every instance of
 * an object type that is not independent plays some role. Roles opposite
 * its preferred identifier's roles (a link fact type's proxy stands for
 * the objectified role) and roles of fully derived fact types say nothing
 * of that. An object type that has a mandatory role (alone or in an
 * inclusive-or) among the others needs nothing more; one that has none
 * has an implied inclusive-or over them, its subtypes' roles too. Kept
 * as NORMA keeps them, one per object type, pointing at it with
 * ImpliedByObjectType. */
- (NSArray<NSString *> *)impliedMandatoryRoles;
@end
