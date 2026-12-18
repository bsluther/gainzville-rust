//! Constructors used in testing to reduce boilerplate and increase readability.

use uuid::Uuid;

use crate::analysis::expr::{
    BinaryExpr, BinaryOp, EntryAccessor, EntryAccessorExpr, Expr, LiteralExpr, SlotId,
};

pub fn eq(lhs: Expr, rhs: Expr) -> Expr {
    Expr::Binary(BinaryExpr {
        op: BinaryOp::Eq,
        lhs: Box::new(lhs),
        rhs: Box::new(rhs),
    })
}

pub fn activity(act_id: Uuid) -> Expr {
    Expr::Literal(LiteralExpr::Activity(act_id))
}

pub fn access_activity(of: Expr) -> Expr {
    Expr::EntryAccessor(EntryAccessorExpr {
        accessor: EntryAccessor::Activity,
        operand: Box::new(of),
    })
}

pub fn slot_ref(slot_id: SlotId) -> Expr {
    Expr::SlotRef(slot_id)
}
