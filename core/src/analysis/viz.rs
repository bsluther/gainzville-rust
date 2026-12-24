use std::collections::HashMap;

use uuid::Uuid;

use crate::{
    analysis::{
        expr::SlotId,
        interpreter::{Cell, EvalError, EvalResult, Tuple},
        ty::TyKind,
    },
    models::activity::Activity,
};

/// The definitions analysis looks things up in: activities today, attributes later. Holds no
/// entries or values.
pub struct Catalog {
    activities: HashMap<Uuid, Activity>,
}
impl Catalog {
    pub fn from_activities(activities: Vec<Activity>) -> Self {
        let map = activities.into_iter().map(|a| (a.id, a)).collect();
        Catalog { activities: map }
    }
    pub fn activity(&self, id: Uuid) -> Option<&Activity> {
        self.activities.get(&id)
    }
}

/// A persistent description of a bar chart, separate from the pipeline that it displays.
pub struct BarSpec {
    pub title: Option<String>,
    pub x: SlotId,
    pub y: SlotId,
}

/// Everything needed to draw one bar chart: computed from a pipeline's result and a `BarSpec`,
/// never stored.
#[derive(Debug, PartialEq)]
pub struct BarData {
    /// The user's title, copied from the BarSpec.
    pub title: Option<String>,
    /// Not derived yet: what the x axis shows ("Activity"), to come from a label on the slot
    /// bound to `BarSpec.x`.
    pub x_label: Option<String>,
    /// Not derived yet: what the y axis shows ("Count"), to come from a label on the slot bound
    /// to `BarSpec.y`.
    pub y_label: Option<String>,
    /// How to write the y values. Not derived yet: to come from the type of the slot bound to
    /// `BarSpec.y`.
    pub y_format: NumberFormat,
    /// One label per bar position, in display order. Positions with no data are included, so the
    /// axis doesn't change shape when the data does.
    ///
    /// Labels don't identify a position: activity names aren't unique, so two activities with the
    /// same name give two positions that look alike. If positions ever need telling apart (to
    /// select one, or drill into it), this likely becomes a struct carrying a stable id next to
    /// the label.
    pub x_labels: Vec<String>,
    /// One value per bar position, aligned to `x_labels` by index. `None` means no data, which is
    /// different from a measured zero.
    pub values: Vec<Option<f64>>,
}

/// How a number is written on a chart. The drawing side turns this into locale-correct text.
#[derive(Debug, PartialEq)]
pub enum NumberFormat {
    /// A whole number of things.
    Count,
}

pub fn bar_data(tuples: &[Tuple], spec: &BarSpec, catalog: &Catalog) -> EvalResult<BarData> {
    let mut pairs = tuples
        .iter()
        .map(|t| {
            let x_cell = t
                .get(&spec.x)
                .ok_or(EvalError::UnknownSlot { slot_id: spec.x })?;
            let x_label = label(x_cell, catalog)?;

            // Note for posterity: this is an awesome example of why pattern matching is amazing.
            let y_value = match t.get(&spec.y) {
                Some(Cell::Int(n)) => Ok(Some(*n as f64)),
                Some(other) => Err(EvalError::TypeMismatch {
                    expected: TyKind::Int,
                    found: other.kind(),
                }),
                None => Err(EvalError::UnknownSlot { slot_id: spec.y }),
            }?;
            Ok((x_label, y_value))
        })
        .collect::<EvalResult<Vec<_>>>()?;

    // Sorted so the bar order doesn't depend on the order of the tuples. This is byte order, not
    // alphabetical order: every uppercase letter sorts before every lowercase one ("Zercher
    // Squat" before "bench press"), and no locale rules apply.
    pairs.sort_by(|a, b| a.0.cmp(&b.0));
    let (x_labels, y_values): (Vec<_>, Vec<_>) = pairs.into_iter().unzip();

    Ok(BarData {
        title: spec.title.clone(),
        x_label: None,
        y_label: None,
        y_format: NumberFormat::Count,
        x_labels,
        values: y_values,
    })
}

/// Get an axis label from a Cell, if that Cell's type can be used as an axis label.
fn label(cell: &Cell, catalog: &Catalog) -> EvalResult<String> {
    match cell {
        Cell::Activity(id) => match catalog.activity(*id) {
            Some(act) => Ok(act.name.to_string()),
            None => Err(EvalError::UnknownActivity { activity_id: *id }),
        },
        Cell::Boolean(b) => {
            if *b {
                Ok("True".to_owned())
            } else {
                Ok("False".to_owned())
            }
        }
        other => Err(EvalError::UnsupportedAxisLabel {
            found: other.kind(),
        }),
    }
}

#[cfg(test)]
mod tests {
    use uuid::Uuid;

    use crate::{
        analysis::{
            expr::SlotId,
            interpreter::Dataset,
            segment::{
                AggFunction, AggregateDef, GroupByDef, Pipeline, Segment, Source, eval_pipeline,
            },
            viz::{BarData, BarSpec, Catalog, NumberFormat, bar_data},
        },
        testing::{
            constructors::{access_activity, slot_ref},
            fixtures,
        },
    };

    /// `SELECT activity, count(*) FROM entries GROUP BY activity`, drawn as a bar chart: one bar
    /// per activity that has entries, labelled with the activity's name.
    #[test]
    fn count_entries_by_activity_as_bars() {
        let squat = fixtures::activity("Squat");
        let bench = fixtures::activity("Bench Press");
        // Squat is seen first, so the pipeline returns its group first. The bars are sorted by
        // name, which puts Bench Press first: each count has to move with its label.
        let dataset = Dataset::from_entries(vec![
            fixtures::entry(Some(squat.id)),
            fixtures::entry(Some(bench.id)),
            fixtures::entry(Some(squat.id)),
            // No activity: joins no group, so it gets no bar.
            fixtures::entry(None),
        ]);
        let entry_slot = SlotId(Uuid::new_v4());
        let activity_slot = SlotId(Uuid::new_v4());
        let count_slot = SlotId(Uuid::new_v4());

        let pipeline = Pipeline {
            source: Source::Entries {
                slot_id: entry_slot,
            },
            segments: vec![Segment {
                filters: vec![],
                group_by: Some(GroupByDef {
                    slot_id: activity_slot,
                    group_key: access_activity(slot_ref(entry_slot)),
                }),
                aggregations: vec![AggregateDef {
                    slot_id: count_slot,
                    function: AggFunction::Count,
                }],
            }],
        };
        let spec = BarSpec {
            title: Some("Entries by activity".to_owned()),
            x: activity_slot,
            y: count_slot,
        };
        let catalog = Catalog::from_activities(vec![squat, bench]);

        let tuples = eval_pipeline(&pipeline, &dataset).unwrap();
        assert_eq!(
            bar_data(&tuples, &spec, &catalog).unwrap(),
            BarData {
                title: Some("Entries by activity".to_owned()),
                x_label: None,
                y_label: None,
                y_format: NumberFormat::Count,
                x_labels: vec!["Bench Press".to_owned(), "Squat".to_owned()],
                values: vec![Some(1.0), Some(2.0)],
            }
        );
    }
}
