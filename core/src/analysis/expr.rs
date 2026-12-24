// User-authored expressions, which resolve to types (see ./ty.rs) against the catalog and evaluate
// to values (see ./interpreter.rs).

use uuid::Uuid;

#[derive(Clone, Debug)]
pub enum Expr {
    Literal(LiteralExpr),
    Binary(BinaryExpr),
    SlotRef(SlotId),
    EntryAccessor(EntryAccessorExpr),
}

// We want it to be obvious that a SlotId is different than an entity (Entry, Activity, etc.) ID,
// so we use a newtype.
/// A SlotId identifies a slot (aka column) in a tuple or relation (set of tuples). Some uses:
/// - Defining a slot. `Source::Entries(slot_id)`, `GroupByDef.slot_id`, or `AggregateDef.slot_id`.
/// - Reading a slot inside an expression. `Expr::SlotRef(SlotId)`.
/// - Binding a slot to a chart role. `BarSpec.x`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct SlotId(pub Uuid);

#[derive(Clone, Debug)]
pub enum LiteralExpr {
    /// An Activity literal is non-nullable. If a user wants "has no activity", handle that
    /// elsewhere to avoid handling null Activity literals everywhere.
    Activity(Uuid),
}

#[derive(Clone, Debug)]
pub struct BinaryExpr {
    pub op: BinaryOp,
    pub lhs: Box<Expr>,
    pub rhs: Box<Expr>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum BinaryOp {
    Eq,
}

#[derive(Clone, Debug)]
pub struct EntryAccessorExpr {
    pub accessor: EntryAccessor,
    pub operand: Box<Expr>,
}

#[derive(Debug, Clone, Copy)]
pub enum EntryAccessor {
    Activity,
}
