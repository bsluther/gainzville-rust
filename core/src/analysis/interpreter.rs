use std::collections::HashMap;

use uuid::Uuid;

use crate::{
    analysis::{
        expr::{BinaryOp, EntryAccessor, EntryAccessorExpr, Expr, LiteralExpr, SlotId},
        ty::TyKind,
    },
    forest::Forest,
    models::entry::Entry,
};

#[derive(Debug, thiserror::Error, PartialEq)]
pub enum EvalError {
    #[error("Unsupported operand types for operator {op:?}: {lhs:?} and {rhs:?}")]
    InvalidBinaryOperands {
        op: BinaryOp,
        lhs: TyKind,
        rhs: TyKind,
    },
    #[error(
        "Unknown slot reference: slot with ID '{slot_id:?}' does not exist in the current scope."
    )]
    UnknownSlot { slot_id: SlotId },
    #[error("Unknown entry: entry with ID '{entry_id:?}' does not exist in the source data.")]
    UnknownEntry { entry_id: Uuid },
    #[error("Unknown activity: activity with ID '{activity_id:?}' does not exist in the catalog.")]
    UnknownActivity { activity_id: Uuid },
    #[error("Type mismatch: expected {expected:?}, found {found:?}.")]
    TypeMismatch { expected: TyKind, found: TyKind },
    #[error("Cannot use a value of type {found:?} as an axis label.")]
    UnsupportedAxisLabel { found: TyKind },
    #[error("Incomplete segment: a segment needs a group_by or at least one aggregation.")]
    IncompleteSegment,
}
pub type EvalResult<T> = Result<T, EvalError>;

/// A Cell is a value from one of the supported types, i.e. a value of some type Ty.
#[derive(Clone, Debug, PartialEq)]
pub enum Cell {
    Activity(Uuid),
    Boolean(bool),
    Entry(Uuid),
    Int(i64),
}
impl Cell {
    pub fn kind(&self) -> TyKind {
        match self {
            Cell::Activity(_) => TyKind::Activity,
            Cell::Boolean(_) => TyKind::Boolean,
            Cell::Entry(_) => TyKind::Entry,
            Cell::Int(_) => TyKind::Int,
        }
    }
}

/// One tuple, in the relational sense. Contains values (Cells) keyed by the slot ID's.
// Eventually this will want to hold Option<Cell>, when slots could be empty (eg due to aggregation
// like averaging over no values).
pub type Tuple = HashMap<SlotId, Cell>;
/// Backing values for a pipeline.
pub struct Dataset {
    forest: Forest,
}
impl Dataset {
    pub fn from_entries(entries: Vec<Entry>) -> Self {
        Dataset {
            forest: Forest::from(entries),
        }
    }

    /// Get all entries in the dataset, including templates.
    pub fn entries(&self) -> impl Iterator<Item = &Entry> {
        self.forest.entries()
    }

    fn entry(&self, id: Uuid) -> Option<&Entry> {
        self.forest.entry(id)
    }
}

pub fn eval_expr(expr: &Expr, tuple: &Tuple, dataset: &Dataset) -> EvalResult<Option<Cell>> {
    match expr {
        Expr::Literal(lit) => match lit {
            LiteralExpr::Activity(id) => Ok(Some(Cell::Activity(*id))),
        },
        Expr::Binary(bin) => {
            let lhs = eval_expr(&bin.lhs, tuple, dataset)?;
            let rhs = eval_expr(&bin.rhs, tuple, dataset)?;
            eval_binary(bin.op, lhs, rhs)
        }
        Expr::SlotRef(id) => {
            // Lookup the value in the slot in the current tuple.
            tuple
                .get(id)
                .cloned()
                // If the slot exists, wrap the value inside in an option.
                .map(Some)
                // If the slot doesn't exist: looking in a slot that doesn't exist is an error.
                .ok_or(EvalError::UnknownSlot { slot_id: *id })
        }
        Expr::EntryAccessor(EntryAccessorExpr { accessor, operand }) => {
            let Some(operand) = eval_expr(operand, tuple, dataset)? else {
                // Operating over a row where the operand is absent - that's valid. Consider the
                // query:
                //   instant(nearest_ancestor_where(entry, activity == ClimbingSession))
                // Some rows will have no nearest ancestor where activity == ClimbingSession, that
                // isn't an error, it just means that row doesn't match.
                return Ok(None);
            };
            eval_entry_accessor(*accessor, operand, dataset)
        }
    }
}

// How is nullability (absence) handled?
// Example: entry.activity == PushUps, if entry.activity is None we want "absent", and the filter
// drops it.
// - But what about entry.activity == None? Defer, but probably want to handle that
// separately.
// - Consider entry.reps >= 5, we don't want 5 to be nullable, and we don't want
// entry.reps = Null >= null to be true.
fn eval_binary(op: BinaryOp, lhs: Option<Cell>, rhs: Option<Cell>) -> EvalResult<Option<Cell>> {
    let (Some(lhs), Some(rhs)) = (lhs, rhs) else {
        return Ok(None);
    };
    match op {
        BinaryOp::Eq => eval_eq(lhs, rhs).map(Some),
    }
}

/// - The equality operator doesn't know about nullability, it always operates on two present
/// values.
fn eval_eq(lhs: Cell, rhs: Cell) -> EvalResult<Cell> {
    match (&lhs, &rhs) {
        (Cell::Activity(lhs_id), Cell::Activity(rhs_id)) => Ok(Cell::Boolean(lhs_id == rhs_id)),
        (Cell::Boolean(lhs), Cell::Boolean(rhs)) => Ok(Cell::Boolean(lhs == rhs)),
        (Cell::Entry(lhs), Cell::Entry(rhs)) => Ok(Cell::Boolean(lhs == rhs)),
        (Cell::Int(lhs), Cell::Int(rhs)) => Ok(Cell::Boolean(lhs == rhs)),
        _ => Err(EvalError::InvalidBinaryOperands {
            op: BinaryOp::Eq,
            lhs: lhs.kind(),
            rhs: rhs.kind(),
        }),
    }
}

fn eval_entry_accessor(
    accessor: EntryAccessor,
    operand: Cell,
    dataset: &Dataset,
) -> EvalResult<Option<Cell>> {
    let Cell::Entry(entry_id) = operand else {
        return Err(EvalError::TypeMismatch {
            expected: TyKind::Entry,
            found: operand.kind(),
        });
    };
    let Some(entry) = dataset.entry(entry_id) else {
        return Err(EvalError::UnknownEntry { entry_id });
    };
    match accessor {
        EntryAccessor::Activity => Ok(entry.activity_id.map(Cell::Activity)),
    }
}

#[cfg(test)]
mod tests {
    use crate::{
        analysis::{
            expr::{BinaryOp, SlotId},
            interpreter::{Cell, Dataset, EvalError, Tuple, eval_expr},
            ty::TyKind,
        },
        testing::{
            constructors::{access_activity, activity, eq, slot_ref},
            fixtures,
        },
    };
    use std::{assert_matches, collections::HashMap};
    use uuid::Uuid;

    fn new_tuple() -> Tuple {
        HashMap::new()
    }

    fn empty_dataset() -> Dataset {
        Dataset::from_entries(Vec::new())
    }

    #[test]
    fn eval_activity_literal_equality() {
        let tuple = new_tuple();
        let dataset = empty_dataset();
        let act1 = Uuid::new_v4();
        let act2 = Uuid::new_v4();

        let expr_true = eq(activity(act1), activity(act1));
        assert_eq!(
            eval_expr(&expr_true, &tuple, &dataset).unwrap(),
            Some(Cell::Boolean(true))
        );

        let expr_false = eq(activity(act1), activity(act2));
        assert_eq!(
            eval_expr(&expr_false, &tuple, &dataset).unwrap(),
            Some(Cell::Boolean(false))
        );
    }

    #[test]
    fn eval_invalid_operands() {
        let tuple = new_tuple();
        let dataset = empty_dataset();
        let act = Uuid::new_v4();
        let expr_true = eq(activity(act), activity(act));
        let expr_invalid = eq(expr_true, activity(Uuid::new_v4()));

        assert_matches!(
            eval_expr(&expr_invalid, &tuple, &dataset),
            Err(EvalError::InvalidBinaryOperands {
                op: BinaryOp::Eq,
                lhs: TyKind::Boolean,
                rhs: TyKind::Activity
            })
        )
    }

    #[test]
    fn eval_slot_ref() {
        let mut tuple = new_tuple();
        let dataset = empty_dataset();
        let act_slot = SlotId(Uuid::new_v4());
        let act_id = Uuid::new_v4();
        tuple.insert(act_slot, Cell::Activity(act_id));
        let expr_act_eq = eq(slot_ref(act_slot), activity(act_id));
        let unknown_slot = Uuid::new_v4();
        let expr_unknown_slot = slot_ref(SlotId(unknown_slot));

        assert_eq!(
            eval_expr(&slot_ref(act_slot), &tuple, &dataset).unwrap(),
            Some(Cell::Activity(act_id)),
            "slot should contain expected activity ID"
        );
        assert_eq!(
            eval_expr(&expr_act_eq, &tuple, &dataset).unwrap(),
            Some(Cell::Boolean(true)),
            "slot(act_id) == literal(act_id) should evaluate to true"
        );
        assert_matches!(
            eval_expr(&expr_unknown_slot, &tuple, &dataset),
            Err(EvalError::UnknownSlot { .. }),
            "reference to an unregistered slot should be an error"
        )
    }

    #[test]
    fn eval_activity_accessor_equals_literal() {
        let mut tuple = new_tuple();
        let mut dataset = empty_dataset();
        let act_id = Uuid::new_v4();
        let entry = fixtures::entry(Some(act_id));
        let entry_slot_id = SlotId(Uuid::new_v4());

        let expr = eq(activity(act_id), access_activity(slot_ref(entry_slot_id)));

        // 1. Slot is not registered and entry is not in the dataset.
        assert_eq!(
            eval_expr(&expr, &tuple, &dataset).unwrap_err(),
            EvalError::UnknownSlot {
                slot_id: entry_slot_id
            }
        );

        // 2. Slot is registered but entry is not in the dataset.
        tuple.insert(entry_slot_id, Cell::Entry(entry.id));
        assert_eq!(
            eval_expr(&expr, &tuple, &dataset).unwrap_err(),
            EvalError::UnknownEntry { entry_id: entry.id }
        );

        // 3. Slot is registered and entry is in the dataset
        //  => entry.activity == activity evaluates to true.
        dataset = Dataset::from_entries(vec![entry]);
        assert_eq!(
            eval_expr(&expr, &tuple, &dataset).unwrap(),
            Some(Cell::Boolean(true))
        );
    }

    #[test]
    fn eval_accessor_type_mismatch() {
        // Accessor applied to an expression that doesn't evaluate to an Entry.
        let tuple = new_tuple();
        let dataset_empty = empty_dataset();

        let access_non_entry = access_activity(activity(Uuid::new_v4()));
        assert_matches!(
            eval_expr(&access_non_entry, &tuple, &dataset_empty),
            Err(EvalError::TypeMismatch {
                expected: TyKind::Entry,
                found: TyKind::Activity
            })
        );
    }

    #[test]
    fn eval_access_entry_without_activity() {
        // Access an existant entry's activity, when the entry has no activity.
        // Comparing with eq should return None.
        let slot_id = SlotId(Uuid::new_v4());
        let entry = fixtures::entry(None);
        let tuple = Tuple::from([(slot_id, Cell::Entry(entry.id))]);
        let dataset = Dataset::from_entries(vec![entry]);
        let expr = eq(access_activity(slot_ref(slot_id)), activity(Uuid::new_v4()));
        assert_eq!(eval_expr(&expr, &tuple, &dataset).unwrap(), None);
    }
}
