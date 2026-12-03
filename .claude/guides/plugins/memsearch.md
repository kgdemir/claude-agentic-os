# memsearch plugin

Applies when the memsearch plugin is installed.

- **Each project Claude runs for uses its own memsearch database.** Never search or write one
  project's memory from another; a shared database mixes unrelated facts and returns answers
  from the wrong codebase (ADR-0004 in the rules pack).
- **Run `memsearch` from the project root.** Its `milvus.uri` is relative (`.memsearch/milvus.db`),
  so a search or index run from a subfolder makes a new, empty index there. `cd` to the root first,
  or pass `--milvus-uri <root>/.memsearch/milvus.db`.
  *Cost: in one project, recalls run from subfolders left 8 stray indexes (about 78M) beside the
  real one, each holding a stale collection.*
