///|
#export_name("audit")
pub fn audit(text : String) -> String {
  @batchwitness.audit_json(text)
}

///|
#export_name("wireBudget")
pub fn wire_budget() -> Int32 {
  @batchwitness.WIRE_BUDGET
}
