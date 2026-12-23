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
    pub group_by: Option<GroupByDef>,
    pub aggregations: Vec<AggregateDef>,
}

pub struct GroupByDef {
    /// Slot the output goes into.
    pub slot_id: SlotId,
    /// The group by expression used to form group keys.
    pub group_key: Expr,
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
        // A segment with no group_by and no aggregations isn't allowed.
        // A segment with a group_by and no aggregations acts as a distinct operator over the
        // groups: each group results in a tuple with just the group key (no aggregate slots).
        if segment.group_by.is_none() && segment.aggregations.is_empty() {
            return Err(EvalError::IncompleteSegment);
        }
        tuples = eval_segment(tuples, segment, dataset)?;
    }
    Ok(tuples)
}

pub fn eval_segment(
    tuples: Vec<Tuple>,
    segment: &Segment,
    dataset: &Dataset,
) -> EvalResult<Vec<Tuple>> {
    // Filter.
    let filtered = segment
        .filters
        .iter()
        .try_fold(tuples, |acc, pred| filter(acc, pred, dataset))?;
    // Group by and aggregate.
    let output = match &segment.group_by {
        // No group by - treat all tuples as a single group.
        None => vec![output_tuple(None, &filtered, &segment.aggregations)],
        // Form groups, then aggregate groups into new slots.
        Some(group_by) => eval_group_by(filtered, &group_by.group_key, dataset)?
            .into_iter()
            .map(|(key, members)| {
                output_tuple(
                    Some((group_by.slot_id, key)),
                    &members,
                    &segment.aggregations,
                )
            })
            .collect(),
    };
    Ok(output)
}

/// A group's output tuple is the group's key + the group's aggregate(s).
fn output_tuple(key: Option<(SlotId, Cell)>, members: &[Tuple], aggs: &[AggregateDef]) -> Tuple {
    let mut out = Tuple::new();
    if let Some((slot_id, cell)) = key {
        // Group keys mint a new slot in the output tuple.
        out.insert(slot_id, cell);
    }
    for agg in aggs {
        // Each aggregation over this group mints a new slot in the output tuple.
        out.insert(agg.slot_id, eval_aggregation(members, agg));
    }
    out
}

/// A group of tuples created by a group_by: their shared group key and all the tuples in the group.
type TupleGroup = (Cell, Vec<Tuple>);

fn eval_group_by(
    tuples: Vec<Tuple>,
    group_key: &Expr,
    dataset: &Dataset,
) -> EvalResult<Vec<TupleGroup>> {
    let mut groups: Vec<TupleGroup> = Vec::new();
    for tuple in tuples {
        let Some(key) = eval_expr(group_key, &tuple, dataset)? else {
            // Drop tuples where the key is absent.
            continue;
        };

        match groups.iter_mut().find(|(k, _)| *k == key) {
            // If a group does not exist with this key, create one with this tuple.
            None => groups.push((key, vec![tuple])),
            // If a group exists with this key, add this tuple to it.
            Some((_, members)) => members.push(tuple),
        };
    }
    Ok(groups)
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
                AggFunction, AggregateDef, GroupByDef, Pipeline, Segment, Source, eval_pipeline,
                filter, scan_entries,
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
            group_by: None,
            aggregations: vec![AggregateDef {
                slot_id: count_slot,
                function: AggFunction::Count,
            }],
        };
        let pipeline = Pipeline {
            source: Source::Entries {
                slot_id: entry_slot,
            },
            segments: vec![segment],
        };

        assert_eq!(
            eval_pipeline(&pipeline, &dataset).unwrap(),
            vec![Tuple::from([(count_slot, Cell::Int(2))])]
        );
    }

    /// SELECT activity, count(*) FROM entries GROUP BY activity
    #[test]
    fn count_entries_by_activity() {
        let act_a = Uuid::new_v4();
        let act_b = Uuid::new_v4();
        let dataset = Dataset::from_entries(vec![
            entry(Some(act_a)),
            entry(Some(act_b)),
            entry(Some(act_a)),
            // No activity: the group key is absent, so this entry joins no group.
            entry(None),
            Entry {
                is_template: true,
                ..entry(Some(act_a))
            },
        ]);
        let entry_slot = SlotId(Uuid::new_v4());
        let activity_slot = SlotId(Uuid::new_v4());
        let count_slot = SlotId(Uuid::new_v4());

        let segment = Segment {
            filters: vec![],
            group_by: Some(GroupByDef {
                slot_id: activity_slot,
                group_key: access_activity(slot_ref(entry_slot)),
            }),
            aggregations: vec![AggregateDef {
                slot_id: count_slot,
                function: AggFunction::Count,
            }],
        };
        let pipeline = Pipeline {
            source: Source::Entries {
                slot_id: entry_slot,
            },
            segments: vec![segment],
        };

        // One tuple per activity, in the order each activity is first seen.
        assert_eq!(
            eval_pipeline(&pipeline, &dataset).unwrap(),
            vec![
                Tuple::from([
                    (activity_slot, Cell::Activity(act_a)),
                    (count_slot, Cell::Int(2)),
                ]),
                Tuple::from([
                    (activity_slot, Cell::Activity(act_b)),
                    (count_slot, Cell::Int(1)),
                ]),
            ]
        );
    }

    /// SELECT count(*) FROM (SELECT DISTINCT activity FROM entries)
    #[test]
    fn count_distinct_activities() {
        let act_a = Uuid::new_v4();
        let act_b = Uuid::new_v4();
        let dataset = Dataset::from_entries(vec![
            entry(Some(act_a)),
            entry(Some(act_b)),
            entry(Some(act_a)),
            entry(None),
            Entry {
                is_template: true,
                ..entry(Some(act_a))
            },
        ]);
        let entry_slot = SlotId(Uuid::new_v4());
        let activity_slot = SlotId(Uuid::new_v4());
        let count_slot = SlotId(Uuid::new_v4());

        // A group_by with no aggregations: one tuple per distinct activity.
        let distinct_activities = Segment {
            filters: vec![],
            group_by: Some(GroupByDef {
                slot_id: activity_slot,
                group_key: access_activity(slot_ref(entry_slot)),
            }),
            aggregations: vec![],
        };
        // Counts the first segment's output tuples.
        let count = Segment {
            filters: vec![],
            group_by: None,
            aggregations: vec![AggregateDef {
                slot_id: count_slot,
                function: AggFunction::Count,
            }],
        };
        let pipeline = Pipeline {
            source: Source::Entries {
                slot_id: entry_slot,
            },
            segments: vec![distinct_activities, count],
        };

        assert_eq!(
            eval_pipeline(&pipeline, &dataset).unwrap(),
            vec![Tuple::from([(count_slot, Cell::Int(2))])]
        );
    }
}
