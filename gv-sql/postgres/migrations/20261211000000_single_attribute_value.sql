-- Remove the plan/actual split from attribute values: a value row now holds a
-- single optional `value` (JSON as TEXT).
--
-- `plan` is dropped, not merged into `actual`. Attaching an attribute seeded
-- its default into both columns and the app only ever edited `actual`, so
-- `plan` holds stale defaults; coalescing would resurrect values the user
-- cleared.

ALTER TABLE attribute_values DROP COLUMN plan;
ALTER TABLE attribute_values RENAME COLUMN actual TO value;
