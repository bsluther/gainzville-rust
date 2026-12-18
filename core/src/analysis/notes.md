One advantage of writing an interpreter (instead of "compiling" to SQL): in the beginning at least,
it's simple to run the interpreter and see what happens. Perhaps it wouldn't be too difficult to
get the first compilation running. But it seems like an advantage to have a simple starting point.

TODO: make a self-contained Pipeline (in a test, in fixtures, docs, somewhere) expressing the first
use case implemented: counting tuples `WHERE entry.activity == <activity>`.
