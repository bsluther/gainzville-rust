### Turso sync
- [[references#Turso sync 2026]]

Turso sync refers to the Rust rewrite's sync (**not** `libsql`'s sync, the old fork).

[Conflict resolution](https://docs.turso.tech/sync/conflict-resolution): "last push wins".
- At the transaction level? I'd assume so, but they don't say.
- What happens if a later push would violate referential integrity or some other database constraint?
- From an agent looking at the source code
	- Constraints and referential integrity might just be turned off in the server, or it's up to you if you enforce them. A constraint failure would fail the push (and now pull will fail also), and it's up to the client to recover (or throw away local changes and re-bootstrap).
	- Last push wins: per row on insert and per column on update. Deleted rows aren't brought back due to a later update, so deletes are not last push wins. A later insert does complete.

What happens during pull? Rebasing, automatically.