/// Payload-free tag/discriminator for a data type.
#[derive(Debug, PartialEq)]
pub enum TyKind {
    Activity,
    Boolean,
    Entry,
    Int,
}
