# The model first: objects edited, XML for NORMA

Until now the `.orm` XML document was the model. Every change edited the
XML, and `ORMModel` was a read-only projection of it, rebuilt after each
change. Each top-level edit did three passes over the whole model:
- a copy of the whole document, kept for undo;
- the normalizer, which built a projection of its own to keep NORMA's
  denormalized data up;
- the rebuilt projection.

So every edit cost the size of the model, and a run of edits was
quadratic: an import from Core Data, the query tests' setUp, the Fact
Editor's sentences. The projection's objects also lost their identity on
each change, and their weak links went nil under callers that held one
across an edit.

Now the objects are the model. Editors change them, and undo restores them.
The XML is what NORMA reads and writes: it is read once when a file is
opened, and written when it is saved. ORMKit's own data (queries, Core Data
mappings) is saved in the same file, as now. Apps built from a model never
see either ([RUNTIME.md](RUNTIME.md)).

## What stays

- **An unchanged NORMA file is written back byte for byte.**
- **NORMA reads what ORMKit writes.** Everything NORMA keeps that ORMKit
  does not model (the relational and abstraction bridges, name generators,
  extension data, model errors) survives, as it does now.
- **Normalizing a NORMA file changes nothing.** This becomes: a NORMA file
  read and written again, every element written from the model, is the
  same bytes.
- **Every change goes through an editor**, as one undoable step that
  refuses with a reason in words.

## The parts

- **`ORMModel` and its elements**, made mutable inside ORMKit. Read-only
  properties outside ORMKit, as now; the editors set them through a
  private interface. The model holds its elements; links up and across
  are weak, as now, but the model lives as long as the document, so they
  stay valid. Each element keeps its identifier for ever. A derived value
  cached on an element (`familyNames`, `words`) is cleared when what it is
  made of changes.
- **The NORMA reader** (`ORMNormaReader`): the XML into a model, what
  `-[ORMModel readDocument:]` does now. Each element remembers the XML
  element it came from. The document is kept as the **carrier**: what
  ORMKit does not model is found there when writing.
- **The NORMA writer** (`ORMNormaWriter`): the model into the carrier,
  when the document is asked for (`-[ORMModel writtenDocument]`, behind
  `-[ORMEditor document]` and `-documentForSaving`), never while editing.
  For each element changed, made or deleted since the last write, it
  updates, inserts or detaches its XML element; an element a step taken
  back took out goes back where it was. It then writes the denormalized
  data NORMA keeps beside the model, from the model rather than from a
  second projection: played roles, internal constraints, `_IsMandatory`,
  `_Multiplicity`, `_Name`, `_ReferenceMode`, expanded readings, implied
  mandatories. That is what `ORMNormalizer` does now, with what it reads
  turned around. An unchanged model writes nothing, so the file is the same
  bytes.
- **Change tracking.** The model keeps the elements made, changed and
  deleted since the last write, in the order they came
  (`-needsWriting:`), and those an undone or redone step recorded, for
  the NORMA data of what they link to (`-touched:`). The writer tells the
  deleted from the rest by whether the model holds them.
- **Places.** While the writer writes, `ORMXMLPlaces` notes where each
  node it takes out was: its parent, and the nodes before and after it
  (or taken out beside it); and each attribute it takes away, before
  which other. A node the writer wants again (an undone deletion's, a
  container emptied and filled again, a data type, a note) goes back
  there, with its id, so that an undone or redone step writes the bytes
  it was. The namespaces it declared that nothing uses any more go, and
  the containers it made that are left empty.
- **Undo.** Whoever changes an element says so first
  (`-[ORMEditor willChange:]`, `-[ORMModel willChange:]`; the model's own
  link-keeping setters and methods do it for the neighbours they touch).
  A journal (`ORMModelJournal`) open on the model keeps a snapshot of each
  element the first time it is about to change (`-[ORMElement snapshot]`),
  and the model's lists, index and extras as they were when it opened.
  Undo restores those (`-restoreSnapshot:`) and keeps the journal that does
  the change again, for redo. An element made by the step needs no record:
  the model's lists put back no longer hold it. An operation touches a few
  elements, so neither the step nor its undo costs the size of the model.
  A step that may be refused (`group:trying:`) opens a journal of its own
  inside the change's, and refused, restores it. Undone or done again,
  the elements the step wrote need writing again, and those its journal
  recorded touched. An element's XML element is not part of its
  snapshot: where it is written is the writer's.
- **ORMKit's own data** (queries, Core Data mappings, sample populations,
  diagrams' shapes) is model too. Its objects are edited the same way and
  written to their namespaces by the writer. `ORMQuery`, which today reads
  and edits XML directly, gets a query model of its own.

## The checks

- **Byte for byte**: every NORMA fixture read and written unchanged gives
  the same bytes (as now).
- **Full rewrite**: every fixture read, every element marked changed, and
  written, gives the same bytes. This proves the writer says everything
  the model holds as NORMA does, not merely that it writes nothing.
- **Agreement**: during the migration, after every edit in every test, the
  model is compared with one read afresh from the written XML. They must
  agree element for element. This catches a change the writer does not
  carry, or one the editor makes to the XML and not to the model.
- **Undo**: in the editor tests, every operation undone gives a model, and
  its written XML, equal to before it, byte for byte.
- **When it is written**: a session of changes, undos and redos written
  after every step or once at the end writes the same document
  (`testWhatIsWrittenDoesNotDependOnWhen`).
- **Recorded**: in tests, every element of the model is snapshot before
  each change, and after it each one changed must have been recorded, and
  recorded as it was before the change (`-[ORMEditor checkRecorded:in:]`):
  a change made without `willChange:` first is one undo would miss.

## Steps

Each step keeps every test passing.

0. **The model's API made whole** (done). What other code worked out for
   the model is the model's own, made once where it is asked often:
   - fact types: `displayText`, `readingFromRole:`, `subtype`, `supertype`,
     `implicitRole`, `isBinary`, `linkFactTypes`, `isLinkFactType`;
   - readings: `parsedText`, `words`, `readsFromFirstRole`;
   - object types: `family`, `familyNames`, `isCompatibleWith:`,
     `identifiedType`, `valueType`, `referenceModeRole`;
   - roles: `proxies`;
   - every element: `definitionText`, `noteText`;
   - the model: `objectTypeNamed:` from a table.

   `isMandatory` and `isUnique` count deontic constraints, as NORMA's
   `_IsMandatory` does; the Core Data mapper maps by `isAlethicMandatory`
   and `isAlethicUnique`, a deontic rule being the app's to check.
1. **The writer, and the full-rewrite check** (done). `ORMNormaWriter`
   writes each kind of element from the model: object types, fact types,
   roles, readings, constraints, value ranges, notes, diagrams and shapes.
   Every NORMA fixture rewrites to the same bytes (`ORMWriterTests`).
   Nothing uses it yet. Values read as numbers (shape bounds, font sizes)
   are compared as read, so NORMA's digits stay. Gaps found on the way:
   a fact type's own `Name` is not told apart from NORMA's derived `_Name`;
   a sequence's role that does not resolve is not in the model, so the
   writer keeps it; role uses' ids are the XML's. Populations, derivation
   rules, queries and mappings come with their editors (step 3).
2. **A model that lasts** (done). The editor keeps one model, read once.
   The agreement check runs in tests (`ORMEditor.checksAgreement`,
   `-[ORMModel disagreementWith:]`), after every change, undo and redo. It
   costs the macOS suite about a tenth more.
3. **The editors, one domain at a time**: object types, fact types and
   readings, constraints, element names and deletion, diagrams and shapes,
   populations, Core Data mappings, queries. Each operation changes the
   model and records its undo. Saving writes through the writer.

   Done. Every operation changes the model and records nothing in the
   XML but through the writer. An operation runs in `-[ORMEditor
   modelChange:with:]`, says which elements it changed (`-wrote:`,
   `-deleted:`), and the editor keeps NORMA's rules (implied mandatories,
   unaries' implicit names, shapes of what is gone, a derivation rule's
   words from its query), is derived and written. Groups edit the XML only
   where a step does. Moved: object types, fact types and readings,
   objectification, constraints, names, definitions and notes, deletion,
   diagrams and shapes, sample populations (role instances elements of
   their own), derivation rules, join paths (the writer makes NORMA's
   role paths), Core Data mappings (`-[ORMModel coreDataMappings]`) and
   queries (`ORMStoredQuery`, the query as the document has it, which
   `ORMQuery` is read from). Each is the same bytes as the XML editors
   wrote, and the agreement check runs on each. Undo, redo and a refused
   step put back the model's objects from its journal; the model is not
   read again.

4. **The normalizer goes**, its rules now the writer's (done). After a
   model change the writer writes what NORMA keeps beside the model for
   the elements touched and those they affect (`-[ORMNormaWriter
   affectedBy:]`, `-writeNormaDataOf:`); the normalizer runs only in
   tests, after every change, as a check that it finds nothing to do.
   Undo copies nothing: the model's journal puts back the model's objects
   (Undo, above), and the document is written from them when asked for;
   in tests an undone or redone change gives back the document's bytes
   exactly. A single edit of OrmMetaModel (163 object types) takes 1.9 ms
   on macOS, from 30.
5. **The XML leaves the rest of ORMKit** (done). `ORMElement.element` is
   the reader's and the writer's private business (the tests declare it to
   look at what was written). What still read the XML reads the model: a
   reading order's or a sequence's refs that are no role
   (`unresolvedRoleIds`), a unary fact kept on its player
   (`isKeptOnPlayer`), the next free name (the model's names, and those of
   what the change took out), whether the file writes ExpandedData and
   implied mandatories. The XML editing path (`change:with:`,
   `documentChange:`, and the normalizer after it) is gone. The harnesses
   that compare every operation's bytes with the XML editors' still give
   the same.
6. **Measure** (macOS, done). An edit of OrmMetaModel (163 object types)
   takes 0.045 ms, from 30 before step 3. The Core Data import round
   trip takes 2.7 s without the test-time checks (16.3 s before).
7. **Links both ways, nothing derived after a change** (done). The model
   keeps each link both ways as it changes: setting a role's player puts
   the role among the object type's played roles and takes it out of the
   last one's; a role's proxies, a role's constraints, a fact type's link
   fact types and what objectifies it, the object type a uniqueness
   constraint identifies are kept up the same way, by the setters and by
   adding and removing elements, each list in the model's order. The
   rest is worked out from the links when asked: supertypes and subtypes,
   internal constraints, a role's being mandatory or unique, reference
   modes, a value constraint's value type, families. A reading's words
   and parsed text are set with its text. What NORMA keeps derived and
   ORMKit reads to keep its style (`_ReferenceMode`, `_Name`) is what the
   writer last wrote. Nothing is cached and nothing is read lazily: the
   diagrams are read with the model. Turned off one at a time, the caches
   and indexes this replaced saved nothing measurable; deriving after a
   change was the cost, and the links remove it. The agreement check
   compares the links with a model read afresh after every change.

   NORMA's rules a change keeps go by the same links, for what the change
   touched: a unary's implicit type is renamed when its reading is no
   longer the one the last change left (`lastUnaryReading`); an object
   type's implied mandatory constraint (`impliedMandatories`) is worked
   out again where its played roles, their constraints or its identifier
   changed, the model noting those types as their links change
   (`relinkedTypes`); shapes are looked at only when an element was taken
   away (`removedIds`). The next free constraint name still reads every
   name, when a constraint is made.

## The model as text

The `.orm` is where a model is kept, and the only place: an app's build
generates what it needs from it (the Core Data model, the code and tables
that keep its rules), and keeps none of it. Two ways change it: ORMDesigner,
and schema text applied to it (`ormtool apply`, `-[ORMSentenceEditor
addFromText:failures:]`).

Schema text is a statement a line, as the verbalizer says it
([VERBALIZATION.md](VERBALIZATION.md)). `ORMSchemaText` writes the model so
(`ormtool forml`), as a listing: a section for each diagram, headed `#` and
its name, with what the diagram shows first in the order of its shapes;
what is on no diagram, and the constraints and queries no shape places,
right after what they name, so that the text reads back into the same model
(the tests read it back and write it again, the same). What the listing
shows that is not a statement is the model's too, in NORMA's own terms:

- a section is a diagram;
- a comment just before a statement is the note of what it says: NORMA's
  `Notes/Note/Text` on an object type, fact type or constraint (NORMA keeps
  notes on constraints too); on a query, an `ormq:Note`, in ORMKit's
  namespace like the query, which a copy for NORMA leaves out;
- a fact type a query derives shows its mark and the query's name ("** By
  query SaleDate."): NORMA's derivation note is the query's words, written
  from it.

So the listing is generated, never kept: an unchanged `.orm` read and
written is the same bytes as before, and NORMA reads what the notes add.

Applied to a model, the text is one change. A statement the model says
already (compared as the listing words it) is left, and the lines after it
go on from it; one it lacks is made, on the diagram of the `#` heading above
it (one of that name the model has, or a new one), else of what it names; a
comment before a line becomes the note of what it says; a line starting
`- ` takes away what it says, and a query given again under its name
replaces it. A form may be given by its own header, without the `Query`
line the listing writes before it: `Form PlaceOrder:` and its outline make
the form, and `- Form PlaceOrder:` takes it away. A model's own listing applied to it changes nothing, every
NORMA fixture the same bytes after (a change that touches nothing in the
document is no step, and leaves it as read). `ormtool build` reads the
same text into a new model: how a model begins, not how it changes.

## Not here

- Concurrent editing, and saving while editing.
- An undo history kept across documents being closed and opened again.
