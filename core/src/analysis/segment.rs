//! One segment in a pipeline. A pipeline consists of stages:
//!   filter -> group_by -> aggregate -> having

use crate::analysis::{
    expr::{Expr, SlotId},
    interpreter::{Cell, Dataset, EvalError, EvalResult, Tuple, eval_expr},
    ty::TyKind,
};

pub fn scan_entries(slot_id: SlotId, dataset: &Dataset) -> Vec<Tuple> {
    dataset
        .entries()
        .filter(|e| !e.is_template)
        .map(|e| Tuple::from([(slot_id, Cell::Entry(e.id))]))
        .collect()
}

pub fn filter(tuples: Vec<Tuple>, predicate: &Expr, dataset: &Dataset) -> EvalResult<Vec<Tuple>> {
    let mut kept: Vec<Tuple> = Vec::new();
    for t in tuples {
        match eval_expr(predicate, &t, dataset)? {
            Some(Cell::Boolean(true)) => kept.push(t),
            // A predicate evaluating to None drops the tuple from the filter, it doesn't error.
            // Example: WHERE entry.activity == PushUps
            // if the entry has no activity, we filter it out.
            Some(Cell::Boolean(false)) | None => {}
            Some(c) => {
                return Err(EvalError::TypeMismatch {
                    expected: TyKind::Boolean,
                    found: c.kind(),
                });
            }
        }
    }
    Ok(kept)
}

#[cfg(test)]
mod tests {
    use uuid::Uuid;

    use crate::{
        analysis::{
            expr::SlotId,
            interpreter::{Cell, Dataset, EvalError, Tuple},
            segment::{filter, scan_entries},
            ty::TyKind,
        },
        models::entry::Entry,
        testing::{
            constructors::{access_activity, activity, eq, slot_ref},
            fixtures::entry,
        },
    };

    fn tuples_from_entries(slot_id: SlotId, entries: &[&Entry]) -> Vec<Tuple> {
        entries
            .iter()
            .map(|e| Tuple::from([(slot_id, Cell::Entry(e.id))]))
            .collect()
    }

    #[test]
    fn filter_keeps_only_tuples_where_predicate_is_true() {
        let act_id = Uuid::new_v4();
        let entry_no_act = entry(None);
        let entry_with_act = entry(Some(act_id));
        let entry_other_act = entry(Some(Uuid::new_v4()));
        let template_entry = Entry {
            is_template: true,
            ..entry(Some(act_id))
        };
        let entry_slot_id = SlotId(Uuid::new_v4());

        let dataset = Dataset::from_entries(vec![
            entry_no_act,
            entry_with_act.clone(),
            entry_other_act,
            template_entry,
        ]);
        let tuples = scan_entries(entry_slot_id, &dataset);

        // WHERE entry.activity == <activity>
        let pred = eq(access_activity(slot_ref(entry_slot_id)), activity(act_id));
        let expected = tuples_from_entries(entry_slot_id, &[&entry_with_act]);
        assert_eq!(filter(tuples, &pred, &dataset).unwrap(), expected);
    }

    #[test]
    fn filter_rejects_non_boolean_predicate() {
        let dataset = Dataset::from_entries(Vec::new());
        let tuples = vec![Tuple::new()];
        let result = filter(tuples, &activity(Uuid::new_v4()), &dataset);
        assert_eq!(
            result.unwrap_err(),
            EvalError::TypeMismatch {
                expected: TyKind::Boolean,
                found: TyKind::Activity
            }
        );
    }
}
