use fractional_index::FractionalIndex;
use sqlx::SqlitePool;

use gv_client::client::SqliteClient;
use gv_core::{
    actions::{Action, CreateActivity, CreateAttribute, CreateEntry, CreateUser},
    error::{DomainError, RejectReason},
    models::{
        activity::{Activity, ActivityName},
        attribute::{Attribute, AttributeConfig, NumericConfig},
        entry::{Entry, Position, Temporal},
        user::User,
    },
    queries::AllEntries,
    validation::{Email, Username},
};

use uuid::Uuid;

#[sqlx::test(migrations = "../gv-sql/sqlite/migrations")]
async fn test_create_user_roundtrip(pool: SqlitePool) {
    let sqlite_client =
        SqliteClient::from_pool(pool, std::sync::Arc::new(gv_core::io::SystemIo::default()));

    let new_id = Uuid::new_v4();
    let new_user = User {
        actor_id: new_id,
        username: Username::parse("sandbox_test".to_string()).unwrap(),
        email: Email::parse("sandbox@test.com".to_string()).unwrap(),
    };

    sqlite_client
        .run_action(Action::CreateUser(CreateUser { user: new_user }))
        .await
        .unwrap();

    sqlx::query("SELECT username, email FROM users WHERE actor_id = ?")
        .bind(new_id)
        .fetch_optional(&sqlite_client.pool)
        .await
        .unwrap()
        .expect("created user should exist in database");
}

/// An action that names something that doesn't exist is refused by its mutator, with a message
/// that names it. Foreign keys are deferred to commit, where a violation arrives as `Database`
/// and can't be told from a mutator that wrote inconsistent deltas, so a missing reference must
/// not get that far.
#[sqlx::test(migrations = "../gv-sql/sqlite/migrations")]
async fn test_missing_references_are_rejected_by_the_mutator(pool: SqlitePool) {
    let client =
        SqliteClient::from_pool(pool, std::sync::Arc::new(gv_core::io::SystemIo::default()));
    let user = Uuid::new_v4();
    client
        .run_action(Action::CreateUser(CreateUser {
            user: User {
                actor_id: user,
                username: Username::parse("refs_test".to_string()).unwrap(),
                email: Email::parse("refs@test.com".to_string()).unwrap(),
            },
        }))
        .await
        .unwrap();
    let stranger = Uuid::new_v4();
    let missing = Uuid::new_v4();

    let log_entry = |owner_id: Uuid, activity_id: Option<Uuid>, position: Option<Position>| Entry {
        id: Uuid::new_v4(),
        activity_id,
        owner_id,
        name: None,
        // A root log entry needs a place on the timeline.
        temporal: if position.is_none() {
            Temporal::Start {
                start: chrono::Utc::now(),
            }
        } else {
            Temporal::None
        },
        position,
        is_template: false,
        display_as_sets: false,
        is_sequence: false,
        is_complete: false,
    };
    let child_position = |parent_id: Uuid| {
        Some(Position {
            parent_id,
            frac_index: FractionalIndex::default(),
        })
    };

    let activity = |owner_id: Uuid, source_activity_id: Option<Uuid>| Activity {
        id: Uuid::new_v4(),
        owner_id,
        name: ActivityName::parse(format!("a{}", &Uuid::new_v4().simple().to_string()[..12]))
            .unwrap(),
        description: None,
        source_activity_id,
    };
    let template_entry = |owner_id: Uuid, activity_id: Uuid, position: Option<Position>| Entry {
        is_template: true,
        temporal: Temporal::None,
        ..log_entry(owner_id, Some(activity_id), position)
    };
    let create_activity = |actor_id: Uuid, activity: Activity, template: Vec<Entry>| -> Action {
        CreateActivity {
            actor_id,
            activity,
            template,
        }
        .into()
    };

    // A valid activity and a valid parent entry, for the cases to hang off.
    let existing = activity(user, None);
    let parent = log_entry(user, None, None);
    for action in [
        create_activity(
            user,
            existing.clone(),
            vec![template_entry(user, existing.id, None)],
        ),
        CreateEntry::from(parent.clone()).into(),
    ] {
        client.run_action(action).await.unwrap();
    }
    let entries_before = client.run_query(AllEntries).await.unwrap().len();

    // Each case: what is missing, the action, and the id its message must name.
    let unowned = activity(stranger, None);
    let sourceless = activity(user, Some(missing));
    let with_foreign_template = activity(user, None);
    let with_dangling_template = activity(user, None);
    let dangling_root = template_entry(user, with_dangling_template.id, None);
    let cases: Vec<(&str, Action, Uuid)> = vec![
        (
            "entry under a missing parent",
            CreateEntry::from(log_entry(user, None, child_position(missing))).into(),
            missing,
        ),
        (
            "entry with an unknown owner",
            CreateEntry {
                actor_id: stranger,
                entry: log_entry(stranger, None, None),
            }
            .into(),
            stranger,
        ),
        (
            "activity with an unknown owner",
            create_activity(
                stranger,
                unowned.clone(),
                vec![template_entry(stranger, unowned.id, None)],
            ),
            stranger,
        ),
        (
            "activity with a missing source activity",
            create_activity(
                user,
                sourceless.clone(),
                vec![template_entry(user, sourceless.id, None)],
            ),
            missing,
        ),
        (
            "activity whose template entry has an unknown owner",
            create_activity(
                user,
                with_foreign_template.clone(),
                vec![template_entry(stranger, with_foreign_template.id, None)],
            ),
            stranger,
        ),
        (
            "activity whose template entry is an instance of a missing activity",
            create_activity(
                user,
                with_dangling_template.clone(),
                vec![
                    dangling_root.clone(),
                    template_entry(user, missing, child_position(dangling_root.id)),
                ],
            ),
            missing,
        ),
        (
            "attribute with an unknown owner",
            CreateAttribute {
                actor_id: stranger,
                attribute: Attribute {
                    id: Uuid::new_v4(),
                    owner_id: stranger,
                    name: "Orphan".to_string(),
                    description: None,
                    config: AttributeConfig::Numeric(NumericConfig {
                        min: None,
                        max: None,
                        integer: true,
                        default: None,
                    }),
                },
            }
            .into(),
            stranger,
        ),
    ];

    for (what, action, named) in cases {
        match client.run_action(action).await {
            Err(DomainError::Rejected(RejectReason::NotFound(message))) => assert!(
                message.contains(&named.to_string()),
                "{what}: the message should name the missing id, got: {message}"
            ),
            other => panic!("{what}: expected Rejected(NotFound), got {other:?}"),
        }
    }

    // The refusals left nothing behind, and the same shapes with real references still work.
    assert_eq!(
        client.run_query(AllEntries).await.unwrap().len(),
        entries_before
    );
    let derived = activity(user, Some(existing.id));
    for action in [
        CreateEntry::from(log_entry(
            user,
            Some(existing.id),
            child_position(parent.id),
        ))
        .into(),
        create_activity(
            user,
            derived.clone(),
            vec![template_entry(user, derived.id, None)],
        ),
    ] {
        client.run_action(action).await.unwrap();
    }
}
