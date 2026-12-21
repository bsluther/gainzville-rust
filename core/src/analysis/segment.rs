// TODO: make a self-contained Pipeline (in a test, in fixtures, docs, somewhere) expressing the first
//  use case implemented: counting tuples `WHERE entry.activity == <activity>`.

use crate::analysis::{
    expr::{Expr, SlotId},
    interpreter::{Cell, Dataset, EvalError, EvalResult, Tuple, eval_expr},
    ty::TyKind,
};

/// A Pipeline is a description of a computation from a source to an output relation. Composed
/// from a series of consecutive segments.
pub struct Pipeline {
    pub source: Source,
    pub segments: Vec<Segment>,
}

pub enum Source {
    Entries { slot_id: SlotId },
}

/// A description of one segment in a pipeline, a segment (eventually) consists of stages
///   filter -> group by -> aggregate -> having
pub struct Segment {
    pub filters: Vec<Expr>,
    pub aggregations: Vec<AggregateDef>,
}

pub struct AggregateDef {
    /// Slot the output goes into.
    pub slot_id: SlotId,
    /// The aggregation function used (just count() for now).
    pub function: AggFunction,
}

pub enum AggFunction {
    Count,
}

pub fn eval_pipeline(pipeline: &Pipeline, dataset: &Dataset) -> EvalResult<Vec<Tuple>> {
    // Get the input tuples from the source.
    let mut tuples = match pipeline.source {
        Source::Entries { slot_id } => scan_entries(slot_id, dataset),
    };
    // Evaluate each segment.
    for segment in &pipeline.segments {
        if segment.aggregations.is_empty() {
            return Err(EvalError::MissingAggregation);
        }
        // Filter.
        for pred in &segment.filters {
            tuples = filter(tuples, pred, dataset)?;
        }
        // Aggregate.
        let mut aggregates = Tuple::new();
        for agg in &segment.aggregations {
            aggregates.insert(agg.slot_id, eval_aggregation(&tuples, agg));
        }
        tuples = vec![aggregates]
    }
    Ok(tuples)
}

fn eval_aggregation(tuples: &[Tuple], aggregate_def: &AggregateDef) -> Cell {
    match aggregate_def.function {
        AggFunction::Count => Cell::Int(tuples.len() as i64),
    }
}

/// Get a set of 1-tuples containing all the non-template entries in the dataset.
pub fn scan_entries(slot_id: SlotId, dataset: &Dataset) -> Vec<Tuple> {
    dataset
        .entries()
        .filter(|e| !e.is_template)
        .map(|e| Tuple::from([(slot_id, Cell::Entry(e.id))]))
        .collect()
}

/// A filter operation on a set of tuples, evaluated according to the provided predicate expression.
/// The predicate predicate should evalute to true, false, or None (absent).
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
            segment::{
                AggFunction, AggregateDef, Pipeline, Segment, eval_pipeline, filter, scan_entries,
            },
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

    /// SELECT count(*) FROM entries WHERE activity = <activity>
    #[test]
    fn count_entries_of_activity() {
        let act_id = Uuid::new_v4();
        let dataset = Dataset::from_entries(vec![
            entry(Some(act_id)),
            entry(Some(act_id)),
            entry(Some(Uuid::new_v4())),
            entry(None),
            Entry {
                is_template: true,
                ..entry(Some(act_id))
            },
        ]);
        let entry_slot = SlotId(Uuid::new_v4());
        let count_slot = SlotId(Uuid::new_v4());

        let segment = Segment {
            filters: vec![eq(access_activity(slot_ref(entry_slot)), activity(act_id))],
            aggregations: vec![AggregateDef {
                slot_id: count_slot,
                function: AggFunction::Count,
            }],
        };
        let pipeline = Pipeline {
            source: super::Source::Entries {
                slot_id: entry_slot,
            },
            segments: vec![segment],
        };

        assert_eq!(
            eval_pipeline(&pipeline, &dataset).unwrap(),
            vec![Tuple::from([(count_slot, Cell::Int(2))])]
        );
    }
}
