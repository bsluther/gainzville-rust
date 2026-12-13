### Turso sync 2026
- https://turso.tech/blog/sync-benchmark
- [[turso-sync-blog]]

Compares sync between `libsql` (their old sqlite fork) and `Turso` (Rust rewrite of SQLite).
- Problem with SQLite: no good way to get a logical stream of changes.
- `libsql`: sync physical pages.
- Practical implementation in `libsql` was "plagued with issues that were too much to handle".
	- Slightly disheartening since they continue to offer it. They never pushed sync hard in my experience, but a little damaging to trust to now reveal it was "plagued with issues".
- The big thing Turso offers `libsql` couldn't: change data capture.

"We had many reasons to rewrite SQLite. But doing sync right was at the very top of the list."
- They didn't talk a ton about sync during the rewrite... marketing?


### Wilson 2014
["Testing Distributed Systems w/ Deterministic Simulation" by Wil Wilson](https://youtu.be/4fFDFbi3toc?si=85LEC2XNX5deYAh2)
- StrangeLoop 2014.
- Wil Wilson on DST at FoundationDB, before he started Antithesis.
- [[transcript-wil-wilson-foundationdb-dst-strange-loop]]
###### Test files
- 16:07
- I.e. workloads?
Test files declare two sets of things:
- A set of stuff the system is going to try to achieve.
- A set of stuff that's going to try to prevent it from achieving that.

###### Cycle test
- 16:24
Idea: start out with something valid, do a bunch of stuff that should maintain some property, then check for that property.

###### Get off the happy path with`BUGGIFY`
`BUGGIFY` is a macro, expand to something like "do this, if you're in simulation, with probability something-small".
- 24:00
- Example he references from earlier in the talk: two nodes talk over the wire, really the contract doesn't say anything about ordering, but in reality one system almost always sends messages in order. Then one day, something goes wrong, and they're sent out of order.
- So my interpretation is that  `BUGGIFY` would choose to do the thing that usually happens very rarely, send messages out of order.
- Implication: `BUGGIFY` doesn't *break* any contracts, it just does things that are valid but weird or rare and could cause problems. That's as opposed to `BUGGIFY` just straight up breaking the rules, like sending a message that's a lie.
	- I.e. `BUGGIFY` is not *byzantine*.

```cpp
if (BUGGIFY) toSend = std::min(toSend, g_random->randomInt(0, 1000));
```
- `send` never sends all the bytes, so this just forces the bytes sent to be abnormally low.

```cpp
when(Void _ = wait(BUGGIFY
	? Never() 
	: delay(g_network->isSimulated() ? 20 : 900 
) ) {
    req.reply.sendError(timed_out());
}
```
- `BUGGIFY` turns off a timeout to force callers to handle the case where the server never calls the callback.