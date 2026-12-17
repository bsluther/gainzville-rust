use uuid::Uuid;

use crate::models::entry::{Entry, Temporal};

pub fn entry(act_id: Option<Uuid>) -> Entry {
    Entry {
        id: Uuid::new_v4(),
        owner_id: Uuid::new_v4(),
        name: None,
        activity_id: act_id,
        position: None,
        temporal: Temporal::None,
        display_as_sets: false,
        is_complete: false,
        is_sequence: false,
        is_template: false,
    }
}
