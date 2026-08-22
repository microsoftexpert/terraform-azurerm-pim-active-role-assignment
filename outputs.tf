###############################################################################
# Identity -- the keystone first
###############################################################################

output "id" {
  description = "Terraform's own composite ID for the assignment. Emitted first; this is the value siblings consume. Shape: {scope}|{role_definition_id}|{principal_id}. It is NOT an Azure Resource ID and Azure holds nothing that matches it -- the underlying PIM schedule gets a fresh server-side ID every time the assignment is touched, which is why the provider searches for the schedule on each read rather than fetching it by ID. Two configurations naming the same scope, role and principal describe the same grant and will collide."
  value       = azurerm_pim_active_role_assignment.this.id
}

output "scope" {
  description = "Scope the role was granted at, as recorded. Half of the grant: the same role at a subscription reaches everything inside it, and at one resource group reaches only that group."
  value       = azurerm_pim_active_role_assignment.this.scope
}

output "role_definition_id" {
  description = "Fully qualified Resource ID of the role that was granted. What that role can actually do is not visible here -- this module never reads the role definition, so Reader and Owner differ by one GUID in this string and in nothing else it can show you."
  value       = azurerm_pim_active_role_assignment.this.role_definition_id
}

output "principal_id" {
  description = "Entra object ID of the principal holding the role."
  value       = azurerm_pim_active_role_assignment.this.principal_id
}

output "principal_type" {
  description = "Principal type as Azure resolved it: User, Group, ServicePrincipal and so on. Resolved by the platform rather than supplied, so it is the authoritative answer to what kind of identity was granted the role -- and the value that decides whether the eligible sibling was even an option."
  value       = azurerm_pim_active_role_assignment.this.principal_type
}

output "justification" {
  description = "Justification recorded with the request, as read back. Reliable while the underlying PIM request record still exists; after it ages out this reflects state rather than Azure, because the fallback read path does not repopulate it."
  value       = azurerm_pim_active_role_assignment.this.justification
}

output "ticket_number" {
  description = "Change-ticket number recorded with the request, or null. Free text that Azure does not correlate with any ticketing system."
  value       = try(azurerm_pim_active_role_assignment.this.ticket[0].number, null)
}

output "ticket_system" {
  description = "Change-ticket system name recorded with the request, or null. Also uncorrelated free text."
  value       = try(azurerm_pim_active_role_assignment.this.ticket[0].system, null)
}

output "role_definition_guid" {
  description = "The role's bare GUID, taken as the last segment of role_definition_id. Useful for matching against a built-in role catalogue; it is not the value this resource accepts as input."
  value       = try(reverse(split("/", var.role_definition_id))[0], null)
}

output "scope_kind" {
  description = "Which kind of scope the role was granted at, derived from the scope string: managementGroup, subscription, resourceGroup or resource. Emitted because all four look like a string beginning with a slash in a plan diff and they differ enormously in reach."
  value       = startswith(lower(var.scope), "/providers/microsoft.management/managementgroups/") ? "managementGroup" : length(split("/", var.scope)) == 3 ? "subscription" : length(split("/", var.scope)) == 5 && lower(split("/", var.scope)[3]) == "resourcegroups" ? "resourceGroup" : "resource"
}

output "subscription_id" {
  description = "Subscription GUID parsed out of scope, or null when the grant is at a management group. This is where the assigning identity needs Owner or User Access Administrator."
  value       = startswith(lower(var.scope), "/subscriptions/") ? try(split("/", var.scope)[2], null) : null
}

output "management_group_name" {
  description = "Management group name parsed out of scope, or null when the grant is not at a management group. A management-group grant reaches every subscription beneath it, present and future."
  value       = startswith(lower(var.scope), "/providers/microsoft.management/managementgroups/") ? try(split("/", var.scope)[4], null) : null
}

###############################################################################
# The schedule, as Azure recorded it
#   start_date_time and end_date_time are written into state ONCE and are never
#   refreshed afterwards -- see recorded_schedule_times_are_frozen_in_state.
#   The two duration fields ARE re-read on every refresh.
###############################################################################

output "schedule_start_date_time" {
  description = "When the grant begins, as recorded. Populated by Azure even when the caller supplied no schedule, because the field is computed and defaults to the moment the request was processed."
  value       = try(azurerm_pim_active_role_assignment.this.schedule[0].start_date_time, null)
}

output "schedule_end_date_time" {
  description = "Absolute end of the grant, as recorded, or null when there is none. Null here is the shape of a permanent grant, so read it alongside is_permanent_active_assignment rather than on its own -- a null could also mean the expiry was expressed as a duration."
  value       = try(azurerm_pim_active_role_assignment.this.schedule[0].expiration[0].end_date_time, null)
}

output "schedule_duration_days" {
  description = "Expiry expressed in days, re-parsed from the ISO 8601 duration Azure returns on every refresh. Null when the expiry was set some other way or not at all."
  value       = try(azurerm_pim_active_role_assignment.this.schedule[0].expiration[0].duration_days, null)
}

output "schedule_duration_hours" {
  description = "Expiry expressed in hours, re-parsed from the ISO 8601 duration Azure returns on every refresh. Null when the expiry was set some other way or not at all."
  value       = try(azurerm_pim_active_role_assignment.this.schedule[0].expiration[0].duration_hours, null)
}

###############################################################################
# Standing access -- the question this module exists to answer
#   Derived from the INPUT, so these are known at plan time, before the grant
#   is made rather than after.
###############################################################################

output "is_permanent_active_assignment" {
  description = "THE headline fact about this resource. True when the grant has no end at all: the principal holds the role from now until someone removes it. It is true for the minimal three-argument call, true when schedule carries only a start_date_time, and true whenever the expiration sets none of its three fields -- the provider builds an expiration of type NoExpiration first and only replaces it when one of those fields carries a value, so permanence is the default rather than a request. Microsoft's PIM deployment guidance is to \"keep zero permanently active assignments for roles other than your emergency access accounts\"; a true here on anything else is worth a conversation. It is not always avoidable, because a service principal or managed identity cannot be made eligible."
  value       = try(var.schedule.expiration.duration_days, null) == null && try(var.schedule.expiration.duration_hours, null) == null && try(var.schedule.expiration.end_date_time, null) == null
}

output "is_time_bound" {
  description = "True when the grant carries an expiry in any of its three forms. The positive counterpart to is_permanent_active_assignment, emitted separately so a policy check can assert on a true rather than on the absence of one."
  value       = try(var.schedule.expiration.duration_days, null) != null || try(var.schedule.expiration.duration_hours, null) != null || try(var.schedule.expiration.end_date_time, null) != null
}

output "expiration_form" {
  description = "How the expiry was expressed: duration_days, duration_hours, end_date_time, or none. The three forms are mutually exclusive and are sent to Azure in different shapes, so a report that groups assignments by expiry needs to know which one was used before it can compare two of them."
  value       = try(var.schedule.expiration.duration_days, null) != null ? "duration_days" : try(var.schedule.expiration.duration_hours, null) != null ? "duration_hours" : try(var.schedule.expiration.end_date_time, null) != null ? "end_date_time" : "none"
}

output "azure_expiration_duration" {
  description = "The exact ISO 8601 duration string the provider builds and sends, such as P30D or PT8H, or null when the expiry is an absolute end date or the grant is permanent. Emitted because this is the form the value takes in the PIM record and in the portal, and because it is the value Azure re-parses back into duration_days or duration_hours on every refresh -- a mismatch between what was typed and what appears here is where a rounding surprise would show."
  value       = try(var.schedule.expiration.duration_days, null) != null ? format("P%dD", var.schedule.expiration.duration_days) : try(var.schedule.expiration.duration_hours, null) != null ? format("PT%dH", var.schedule.expiration.duration_hours) : null
}

output "has_schedule" {
  description = "True when the caller supplied a schedule block at all. Weaker than it looks: a schedule can be supplied and the assignment still be permanent, which is why is_permanent_active_assignment exists and this does not answer the same question."
  value       = var.schedule != null
}

output "has_justification" {
  description = "True when a justification was recorded. An active assignment involves no approval and no activation event, so the justification and the ticket are the only account of why the grant exists."
  value       = var.justification != null
}

output "has_ticket" {
  description = "True when change-ticket metadata was recorded. The provider replays it on removal as well as on creation, so a ticket set here appears at both ends of the assignment's life in the PIM audit history."
  value       = var.ticket != null
}

###############################################################################
# Platform and lifecycle facts
#   Consequential, invisible in state, and not inferable from any other field.
###############################################################################

output "principal_holds_the_role_without_activating" {
  description = "Constant true. This is what ACTIVE means, and it is the entire difference from the eligible sibling. Microsoft's definition: \"Active - User doesn't have to perform any action to use the role.\" No activation step means no multifactor challenge at activation, no approval workflow, no per-use justification prompt and no activation event in the audit log -- the controls PIM is usually bought for apply to eligible assignments, not to this one."
  value       = true
}

output "active_assignment_is_the_only_pim_option_for_non_human_principals" {
  description = "Constant true. Microsoft documents that eligible role assignments cannot be created for applications, service principals or managed identities \"because they can't perform the activation steps\". So for a workload identity this resource is not a shortcut past just-in-time access -- it is the only PIM assignment available, and a permanent grant to a managed identity is often the correct design rather than a lapse. For a human principal the same permanence usually is a lapse."
  value       = true
}

output "abac_conditions_require_the_eligible_sibling" {
  description = "Constant true. azurerm_pim_eligible_role_assignment carries condition and condition_version and this resource carries neither, so an active PIM assignment made here cannot be narrowed by an attribute-based access-control condition -- there is no argument to put one in. A grant that needs to be conditioned has to be made eligible instead, or written as a plain role assignment that supports conditions."
  value       = true
}

output "changing_any_input_revokes_and_regrants_access" {
  description = "Constant true. Every argument on this resource is ForceNew, including justification and the ticket fields. There is no in-place update at all, so correcting a typo in prose destroys the assignment and requests a new one, and the principal loses the role for the interval between. The module's timeouts tail carries no update key for the same reason."
  value       = true
}

output "destroy_sends_a_pim_admin_remove_request" {
  description = "Constant true. Destroy is a real revocation, not a forget: the provider raises a PIM AdminRemove request against the schedule and then polls until the schedule disappears. It records the justification \"Removed by Terraform\" on that request and reattaches the ticket metadata from state, so the removal is attributable in the PIM audit history. Where the schedule is still awaiting approval or provisioning rather than granted, the provider cancels the original request instead of removing it."
  value       = true
}

output "removal_is_retried_until_the_minimum_active_duration_elapses" {
  description = "Constant true. Azure refuses to remove an assignment that is still newer than the minimum active duration, returning ActiveDurationTooShort. The provider treats that as pending and retries at one-minute intervals until the delete timeout runs out, so destroying an assignment shortly after creating it legitimately takes minutes. A destroy that appears to hang is usually this. It also handles the opposite case: if the principal itself has gone away, Azure answers RoleAssignmentDoesNotExist and the provider treats the assignment as already removed."
  value       = true
}

output "recorded_schedule_times_are_frozen_in_state" {
  description = "Constant true. The provider writes start_date_time and end_date_time into state only when they are not already present, deliberately, because Azure advances the returned values while a request is being processed and refreshing them would produce a permanent diff. The consequence to plan for: once recorded, a schedule change made in the portal is never read back and never appears as drift. What Terraform shows for those two fields is what Terraform last wrote, not what Azure currently holds."
  value       = true
}

output "durations_are_re_read_from_azure_on_every_refresh" {
  description = "Constant true, and the exception to the field above. duration_days and duration_hours are re-parsed unconditionally from the ISO 8601 duration Azure returns, so an expiry expressed as a duration IS drift-checked while one expressed as an end date is not. If drift detection on the schedule matters, prefer duration_days or duration_hours over end_date_time."
  value       = true
}

output "disappearance_of_the_assignment_is_detected_as_a_recreate" {
  description = "Constant true, and the answer to what happens when a schedule lapses. The provider locates this assignment by searching the PIM schedules at the scope; when no matching schedule is found it marks the resource gone. So an expired, revoked or manually removed assignment does surface -- as a proposal to CREATE it again on the next plan, not as a change to the schedule fields. A plan that suddenly wants to add this resource back is reporting that the access ended."
  value       = true
}

output "only_direct_member_assignments_are_managed" {
  description = "Constant true. The search that locates this assignment accepts only schedules whose member type is Direct, so access the same principal holds at the same scope through group membership is invisible to this module and is neither managed nor reported by it. Destroying this resource removes the direct grant and leaves any inherited one in place -- the principal may still hold the role afterwards, and nothing here will say so."
  value       = true
}

output "request_history_retention_days" {
  description = "Constant 45. A PIM assignment is represented by a long-lived schedule plus request records that carry the richer detail, and the provider's own note is that requests \"expire after 45 days, so after this time we can only partially populate the resource attributes from the Schedule\". After that window justification and ticket are no longer repopulated from Azure on refresh, and principal_id, principal_type and role_definition_id come from the schedule instead. Long-lived assignments end up with an audit trail that outlives the record it was read from."
  value       = 45
}

output "pim_policy_can_reject_a_request_this_module_accepts" {
  description = "Constant true. The PIM role management policy attached to a role decides whether permanent active assignments may be created at all and what maximum duration a time-bound one may have. That policy is not visible to the provider or to this module, so a configuration that validates and plans cleanly can still fail at apply -- Microsoft documents the equivalent Entra-role case as a 400 Bad Request \"for violation of the expiration rule\". Treat a permanent grant that applies successfully as evidence the policy permits permanence, which is itself worth reviewing."
  value       = true
}

output "requires_entra_id_p2_licensing" {
  description = "Constant true. PIM assignments require Microsoft Entra ID P2 or Entra ID Governance licensing for the tenant and for the assigned principal. Nothing in the provider schema knows this, so an unlicensed tenant produces an apply-time failure rather than a plan-time one."
  value       = true
}

output "this_module_ships_no_tags_variable" {
  description = "Constant true. azurerm_pim_active_role_assignment exposes no tags attribute anywhere in its schema, so the universal tail here is timeouts only, and that tail carries create, read and delete but no update. A PIM assignment is an authorization record rather than a tracked ARM resource; tag the resources at the target scope instead."
  value       = true
}
