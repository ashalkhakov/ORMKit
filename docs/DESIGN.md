# Design

ORMKit's objects are designed by their responsibilities (Wirfs-Brock and
Wilkerson's Responsibility-Driven Design; Wirfs-Brock and McKean, *Object
Design: Roles, Responsibilities, and Collaborations*). Each responsibility,
something an object knows, does or decides, has one owner: the object that
holds the information it needs. Others ask that object; they do not work it
out again. [ARCHITECTURE.md](ARCHITECTURE.md) has the parts and the
libraries they use; this has who does what.

## Roles

| Role | Here |
|---|---|
| **Information holder** knows facts and answers questions about them | the model's elements (`ORMModel.h`: object types, fact types, roles, readings, constraints, value constraints, data types, notes), diagrams and shapes, `ORMQuery` and its nodes and steps, `ORMFlow`, the role paths and sample population (`ORMPath.h`), `ORMCDModel` and its entities, `ORMCoreDataMapping`; in ORMRuntime, `ORMQueryPlan`, `ORMTables` and its rules, `ORMForm` (the form's contract) |
| **Structurer** keeps objects and the links between them | `ORMModel` (every element by id, read from the XML), `ORMModelJournal` (the elements a change touched, as they were), `ORMXMLPlaces` (where the writer took nodes out of the document), `ORMSamplePopulation` |
| **Service provider** does one kind of work on request | `ORMVerbalizer`, `ORMQueryPlanner`, `ORMValidationGenerator`, `ORMJoinedFacade`, `ORMCoreDataMapper`, `ORMODataAnnotator`, `ORMFormDocument`, `ORMFormCustomization`, `ORMPopulationChecker`, `ORMPopulationGenerator`, `ORMPopulationStore`, `ORMRuleChecker`, `ORMDeriver`, `ORMIssueFinder`, `ORMEntityMerger`, the readers of text (`ORMValueConstraintParser`, `ORMReadingText`, `ORMFactSentence`, `ORMConstraintSentence`, `ORMOutlineReader`, `ORMSchemaText`); in ORMRuntime, `ORMQueryInterpreter`, `ORMValidator`, `ORMQueryPlanChecker`, the cursors |
| **Coordinator** runs a process by asking others, deciding little | `ORMEditor` (the editing session) and its parts (`ORMObjectTypeEditor`, `ORMFactTypeEditor`, `ORMConstraintEditor`, `ORMDiagramEditor`, `ORMElementEditor`, `ORMPopulationEditor`), the feature editors (`ORMQueryEditor`, `ORMMappingEditor`, `ORMFlowEditor`, `ORMSentenceEditor`, `ORMCoreDataImporter`), `ORMCoreDataSync`, `ORMFlowWalk`; in ORMRuntime, `ORMSaveHook`, `ORMFormSession`, `ORMFlowSession` |
| **Controller** decides how a window answers the user | ORMDesignerKit's documents and window controllers: `ORMDocument`, `ORMWindowController`, `ORMModelViewController`, `ORMQueryController`, `ORMCoreDataController`, `ORMFlowDocument`, `ORMFlowWindowController`, `ORMFlowPlayController`; UDCode's ORM2 extension's: `ORM2Document` (an .orm file as UDCode's custom document), `ORM2EditorViewController`, `ORM2FlowEditorViewController`, `ORM2NewFlowSheet` (File from Template…'s ORM2 Flow options) |
| **Interfacer** turns objects into what a person or another system sees, and back | `ORMNormaWriter` and `ORMXML` (NORMA's file), `ORMCDModel`'s contents (Xcode's), `ORMDiagramPainter` (ORM2's notation, onto DiagramKit's surfaces), `ORMQueryOData` (the OData service), ORMRuntime's form sources (`ORMFormStore`, a Core Data context; `ORMFormService`, the OData service), ormtool; ORMDesignerKit's views and panes: `ORMCanvasView`, `ORMFlowCanvasView`, `ORMInspectorView`, `ORMModelBrowser`, `ORMInsertPalette`, `ORMSearchNavigator`, `ORMIssuesView`, `ORMPopulationView` |

## Where a responsibility goes

- **What an element knows or can work out from the model** is a method of
  its class in `ORMModel.h`: a role's opposite role, a fact type's primary
  reading, a constraint's roles and the constraint it says "exactly one"
  with, a value constraint's ranges as a diagram shows them and as a
  reader says them. Where the answer needs another part of the library,
  it is a category of the element's class in that part, prefixed
  `ORM`: `-[ORMReading spokenText]` is the verbalizer's (`ORMSpoken`),
  `-[ORMShape paintOn:state:]` the painter's (`ORMDrawing`).
- **Finding elements** is the model's or the element's class's:
  `-[ORMModel elementWithId:]`, `-[ORMModel objectTypeNamed:]`,
  `+[ORMQuery queriesInModel:]`, `+[ORMQuery queryWithId:inModel:]`,
  `-[ORMModel storedQueryWithId:]`. No one else walks the model's lists
  to find one.
- **Making, changing and removing an element** is a part editor's, through
  `ORMEditor`: the part editor says which elements it is about to change
  (`willChange:`), changes the model's objects and says which it changed,
  as one undoable step; the model keeps them for writing. The model is
  read from the XML when the document is opened, and written into it
  (`ORMNormaWriter`) only when the document is asked for; undo, redo and
  a refused step put back its objects from the model's journal
  (`ORMModelJournal`), never by reading the XML. The editor refuses with a reason in words. What cannot stand without an element is
  the element's to say (`-[ORMElement dependents]`); the editor removes it
  all as one change.
- **A process across objects** (a save, a flow, a form being filled in, a
  synchronization) is a coordinator's: it asks the objects and the
  services, and holds no facts of its own.
- **Work on the model that makes something else** (FORML, a plan, code, an
  XForms document, a sample population) is a service provider's. It asks
  the elements what they know; it does not work it out again from their
  parts.
- **A controller** asks the editor and the services and shows what they
  answer through its views. It changes the model only through the editor,
  and does not decide what the model decides.
- **A free C function** is only for what belongs to no object: a value's
  arithmetic, text (a name as a reader says it, `ORMSpokenName`; the
  article before it, `ORMArticle`), NORMA's XML conventions (`ORMXML.h`),
  geometry.

## Cards

### Model (`ORMModel`)
- **Keeps:** every element of the document by id, read from the XML
  when it is opened: object types, fact types, constraints, data types,
  notes, diagrams and the stored queries; the elements made, changed and
  deleted since the document was last written, in order
  (`needsWriting:`), and those an undone or redone step put back
  (`touched:`).
- **Finds:** an element by id, an object type by name, a stored query by
  id or by one of its parts, the stored derivation of a fact type.
- **Does:** keeps its links both ways as elements change, recording in
  each journal open on it every element about to change
  (`willChange:`), its own included as it links them; gives its document
  written (`writtenDocument`), having the writer write what it kept.
- **Collaborates with:** `ORMEditor`, whose part editors change its
  elements; `ORMModelJournal`; `ORMNormaWriter`.

### Object type (`ORMObjectType`)
- **Knows:** its kind (entity or value), its reference mode and the value
  type for it, its data type, its value constraint, the roles it plays,
  its subtypes and supertypes and their facts, its preferred identifier,
  the fact type it objectifies.
- **Decides:** whether it is independent, and its display name.
- **Says:** what goes with it (`dependents`): its fact types, its link
  fact types, and its reference mode's value type where nothing else
  plays it.

### Fact type, reading (`ORMFactType`, `ORMReadingOrder`, `ORMReading`)
- **Knows:** its roles, its readings, its internal uniqueness constraints, the
  object type objectifying it, its link fact types; a subtype fact its
  subtype and supertype.
- **Says:** its primary reading, a reading from a role, itself as lists
  and messages name it (`displayText`); a reading its text with the
  players' names (`expandedText`) and as a reader says it, one of each
  player (`spokenText`).
- **Says:** what goes with it (`dependents`): a fact type its roles, its
  unaries' boolean value types, the link fact types for its roles and the
  type objectifying it; a reading its order, where it is the last.

### Role (`ORMRole`)
- **Knows:** its fact type and player, its opposite role, whether it is
  mandatory and unique (alethic too), its value constraint, its
  constraints, the proxies standing for it in link fact types.

### Constraint (`ORMConstraint`)
- **Knows:** its kind and modality, its role sequences and all its roles,
  the fact types they belong to, whether it is internal, simple or
  implied, the object type it identifies, its exclusive-or partner.
- **Decides:** whether it is drawn on a shape of its own (`isExternal`),
  and which constraint says "exactly one" with it (`exactlyOnePartner`).

### Value constraint, value range (`ORMValueConstraint`, `ORMValueRange`)
- **Knows:** its ranges, the value type it constrains, whether its values
  are quoted.
- **Says:** itself as a diagram shows it (`{0..17, 65..120}`) and as a
  reader says it ("from 0 to 17 or from 65 to 120").

### Editing session (`ORMEditor`)
- **Does:** runs every change to the model as one undoable step: opens a
  journal on the model, and tells the model which elements the step
  wrote; on undo, redo or a refused step restores the journal; gives the
  document, written, for saving, for NORMA too.
- **Knows:** the model's state as a number (`version`), a new one after
  every change and the one it had again after an undo or redo, by which a
  document knows whether it is edited.
- **Collaborates with:** its parts (object types, fact types,
  constraints, diagrams, elements, population), `ORMModel`,
  `ORMModelJournal`.

### UDCode's model document (`ORM2Document`)
- **Knows:** its file, its editor and undo manager, the editor and version
  it had when read or saved.
- **Decides:** whether it is edited (another editor, or another version).
- **Finds (its class):** the models in a folder, for a new flow's options.
- **Does:** reads the file into an editor once; writes it at saving and
  gives its text when asked; makes text typed its model, replacing the
  editor as an undoable step, or refuses it with the reason; reads the
  file again on revert.
- **Collaborates with:** `ORMEditor`, UDCode's `UDCodeDocument`
  (`UDCustomDocument`), `ORM2EditorViewController`, which shows its
  editor.

### Model journal (`ORMModelJournal`)
- **Knows:** each element recorded, as it was the first time it was about
  to change; the model's lists, index and extras as they were when it
  opened.
- **Decides:** whether anything it recorded changed (`isEmpty`).
- **Does:** records an element (`-[ORMModel willChange:]` asks each
  journal open on the model); restores what it recorded and gives the
  journal that does the change again.
- **Collaborates with:** `ORMModel`, `ORMElement` (`snapshot`,
  `restoreSnapshot:`).

### Part editors (`ORMObjectTypeEditor`, `ORMFactTypeEditor`, `ORMConstraintEditor`, `ORMDiagramEditor`, `ORMElementEditor`, `ORMPopulationEditor`)
- **Do:** make, change and remove the elements of their kind by id, each
  as the session's change, refusing with a reason; a constraint drawn on
  its own shape is shown on every diagram that shows its fact types in
  the same change.
- **Collaborate with:** `ORMEditor`, `ORMModel`, `ORMNormaWriter`.

### NORMA's file (`ORMNormaWriter`, `ORMXML`)
- **Does:** writes the elements the model kept (`writeChanged:touched:`)
  into the XML elements they were read from, only where they differ,
  with what NORMA keeps denormalized beside them (`affectedBy:`), so an
  unchanged file is written back byte for byte; detaches the XML of the
  elements the model no longer holds; an element without XML gets back
  the node a step taken back took out (`placed:`), or a new one.
- **Collaborates with:** `ORMModel`, `ORMXMLPlaces`.

### Places (`ORMXMLPlaces`)
- **Knows:** while the writer writes, for each node it took out of the
  document, its parent and the nodes beside it; for each attribute it
  took away, the one after it; the containers it made and the
  namespaces it declared.
- **Decides:** where a node goes back: after the nearest node before it
  still there, else before the nearest after it, else last; into a
  container made again since.
- **Does:** puts back a node, a child by a key, an empty container; drops
  the namespaces nothing uses any more.
- **Collaborates with:** `ORMXML`'s helpers (`ORMDetach`,
  `ORMSetAttribute`, `ORMEnsureChild`), which tell it what they take
  out and make.

### Verbalizer (`ORMVerbalizer`)
- **Does:** says the model's elements in FORML, in Halpin's wording, as
  styled spans grouped in sentences, each from the element it is about;
  as plain text and HTML.
- **Collaborates with:** the elements, `ORMReadingText`, `ORMLogic`.

### Entity merger (`ORMEntityMerger`)
- **Does:** finds the model's entity types that may be one
  (`ORMMergeCandidate`), the ways two of them may be made one
  (`mergesOf:and:`), and makes one of two as one change, the Core Data
  mappings keeping both entities as members of its join.
- **Collaborates with:** `ORMEditor`, `ORMCoreDataMapping`.

### Fact Editor (`ORMSentenceEditor`)
- **Does:** reads sentences against the model (`ORMFactSentence`,
  `ORMConstraintSentence`, schema text) and makes what they say through
  the session.

### Query (`ORMQuery`, `ORMQueryNode`, `ORMQueryStep`) and its editor (`ORMQueryEditor`)
- **Knows:** its root, its nodes and steps, what is ticked, its
  conditions, its kind (a list, a constraint, a calculation, a derivation,
  a form), its outline
  and the subschema it reads.
- **Finds:** the model's queries, a query by id.
- **Does (the editor):** adds, changes and removes queries and their
  parts, each as the session's change.

### Planner (`ORMQueryPlanner`)
- **Does:** plans a query through a mapping, by the traces the mapping
  leaves, into an `ORMQueryPlan`; notes what it cannot say whole.
- **Collaborates with:** `ORMQueryPlaces`, `ORMCoreDataMapping`.

### Plan and its backends (`ORMQueryPlan`; `ORMQueryInterpreter`, `ORMQueryOData`)
- **Knows (the plan):** what it reads, its conditions, columns, sorts,
  definitions and variants, as a property list.
- **Does (the backends):** run a plan against a Core Data store, or as
  requests to the OData service, a page at a time.

### Core Data mapping (`ORMCoreDataMapping`, `ORMCoreDataMapper`, `ORMCoreDataSync`, `ORMMappingEditor`)
- **Knows (the mapping):** its options, overrides, joined types and their
  members, its baseline.
- **Does:** the mapper makes the Core Data model from the ORM model; the
  sync writes the `.xcdatamodeld` and brings back what changed on its
  side; the mapping editor changes the mapping through the session.

### Validation code (`ORMValidationGenerator`)
- **Does:** makes the rules Core Data cannot enforce, each with its
  check, its keys, its verbalization and its note (the model's, or a
  sentence in plain words for a rule it makes itself), the stored
  derivations, and the code calling ORMRuntime.
- **Collaborates with:** the elements, `ORMVerbalizer`, `ORMQueryPlanner`,
  `ORMJoinedFacade`.

### Tables and their driver (`ORMTables`, `ORMRule`, `ORMValidator`, `ORMSaveHook`)
- **Knows (the tables):** each entity's rules, the stored derivations in
  order, the joined types, the queries' plans.
- **Does:** the validator checks an object against its entity's rules,
  each violation an `NSError` saying the rule's note; the save hook keeps
  stored derivations up to date before a save.
- **Decides (a rule check):** whether it asks a plan
  (`-[ORMRuleCheck asksAPlan]`).
- **Collaborates with:** the validator asks a plan check of its plan
  checker (`ORMPlanChecking`; `ORMQueryPlanChecker`, by the interpreter,
  found by name), and, with none, leaves a rule that asks one to whoever
  saves: the validator itself imports only the tables.

### Forms (`ORMFormDocument`, `ORMFormCustomization`; `ORMForm`, `ORMFormStore`, `ORMFormService`, `ORMFormSession`)
- **Knows (the form, `ORMForm`):** its table: elements, inputs, groups,
  repeats, its read's, choices' and finding plans, its messages; an
  instance as it opens, of a row, with aggregates; where an error is said
  (`-elementErrorsOf:`). Its store side (`ORMForm+Store.h`: read and
  written through a context) and its service side (`ORMForm+Service.h`:
  requests, and what the service refuses) are categories of their own;
  the contract imports neither the interpreter nor ODataKit.
- **Does (the sources):** answer a session's reads, choices, finding and
  saves through completions (`ORMFormSource`): the store's at once, the
  service's when its answers have come. Nothing in them waits.
- **Does (the session):** holds a form's values by element, and
  coordinates: opens, offers each reference's choices, saves, asking its
  source; each step asynchronous, with a form that waits for it.
- **Does (ORMKit):** the form document makes a form query's XForms
  document and its table; the customization checks a customized copy
  against it.

### Flows (`ORMFlow`, `ORMFlowEditor`, `ORMFlowWalk`; `ORMFlowSession`)
- **Knows (the flow):** its screens, entries and transitions; its model's
  file, relative to its own, and so where its file goes beside a model.
- **Makes:** a new flow of a model (`+flowNamed:ofModelAtURL:`), as File ›
  New Flow and UDCode's ORM2 Flow template start one.
- **Does:** the session goes through a flow from an entry, saying the
  screen to show and what it is given; the walk plays it over the sample
  population.

### Sample population (`ORMPopulationEditor`, `ORMPopulationChecker`, `ORMPopulationGenerator`, `ORMPopulationStore`)
- **Does:** writes instances and facts as NORMA does, checks them against
  the constraints, makes one up that meets them, and puts one in a store
  for queries.

### Issues (`ORMIssueFinder`)
- **Does:** finds what is wrong with a model, or worth knowing, each about
  an element, as the Issues navigator lists them.

### Designer (`ORMDocument`, `ORMWindowController`, `ORMModelViewController` and the panes)
- **Controllers:** hold a document's editor on its undo manager, and
  answer the menus, the tools and the panes by asking the editor and the
  services.
- **Views:** the canvas draws with `ORMDiagramPainter` and turns each
  gesture into one editor operation; the inspector's rows know where
  their value lives and which operation sets it; the navigators show the
  model, its issues and its verbalization searched, and choose what is
  chosen in them.
