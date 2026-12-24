use uuid::Uuid;

use crate::models::{
    activity::{Activity, ActivityName},
    entry::{Entry, Temporal},
};

pub fn activity(name: &str) -> Activity {
    Activity {
        id: Uuid::new_v4(),
        owner_id: Uuid::new_v4(),
        source_activity_id: None,
        name: ActivityName::parse(name.to_owned()).expect("fixture activity name is valid"),
        description: None,
    }
}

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
