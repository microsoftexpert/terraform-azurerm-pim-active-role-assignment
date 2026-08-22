# SCOPE — `terraform-azurerm-pim-active-role-assignment`

## Design intent

An *active* PIM (Privileged Identity Management) role assignment: the principal holds the role now — optionally
time-bounded by an activation schedule — as distinct from the sibling `pim-eligible-role-assignment`, where the
principal must activate the role on demand. Use this for standing (or scheduled) access; use the eligible
variant for just-in-time access.

## In scope

| Resource | Cardinality |
|---|---|
| `azurerm_pim_active_role_assignment` | single (keystone `this`) |

## Out of scope / consumed by id

- The role definition (`azurerm_role_definition` or a built-in) — referenced by `role_definition_id`.
- The principal (user / group / service principal) — referenced by `principal_id`.
- The target scope (subscription / resource group / resource / management group) — referenced by `scope`.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `scope` | `string` | any resource / `terraform-azurerm-resource-group` / `terraform-azurerm-management-group` |
| `role_definition_id` | `string` | `terraform-azurerm-role-definition` (or a built-in role ID) |
| `principal_id` | `string` | `terraform-azurerm-user-assigned-identity` (`principal_id`) or a caller-supplied principal |

## 🔑 Required Azure RBAC Roles / Permissions

Least-privilege at the target scope:

- `Microsoft.Authorization/roleAssignmentScheduleRequests/write` and `/read`
- Assigning a role requires **User Access Administrator** or **Owner** at (or above) the target scope, plus a
  PIM-enabled tenant (Microsoft Entra ID P2).

## Azure Prerequisites

- A Microsoft Entra ID P2 (or equivalent) tenant with PIM enabled.
- The role definition ID and the principal object ID.
- The `Microsoft.Authorization` resource provider available at the target scope.

## Emits

| Output | Description | Kind |
|---|---|---|
| `id` | Terraform's own composite ID for the assignment | Passthrough |
| `scope` | Scope the role was granted at, as recorded | Passthrough |
| `role_definition_id` | Fully qualified Resource ID of the role that was granted | Passthrough |
| `principal_id` | Entra object ID of the principal holding the role | Passthrough |
| `principal_type` | Principal type as Azure resolved it: User, Group, ServicePrincipal and so on | Passthrough |
| `justification` | Justification recorded with the request, as read back | Passthrough |
| `ticket_number` | Change-ticket number recorded with the request, or null | Derived |
| `ticket_system` | Change-ticket system name recorded with the request, or null | Derived |
| `role_definition_guid` | The role's bare GUID, taken as the last segment of role_definition_id | Derived |
| `scope_kind` | Which kind of scope the role was granted at, derived from the scope string: managementGroup, subscription, resourceGroup or resource | Derived |
| `subscription_id` | Subscription GUID parsed out of scope, or null when the grant is at a management group | Derived |
| `management_group_name` | Management group name parsed out of scope, or null when the grant is not at a management group | Derived |
| `schedule_start_date_time` | When the grant begins, as recorded | Derived |
| `schedule_end_date_time` | Absolute end of the grant, as recorded, or null when there is none | Derived |
| `schedule_duration_days` | Expiry expressed in days, re-parsed from the ISO 8601 duration Azure returns on every refresh | Derived |
| `schedule_duration_hours` | Expiry expressed in hours, re-parsed from the ISO 8601 duration Azure returns on every refresh | Derived |
| `is_permanent_active_assignment` | THE headline fact about this resource | Derived |
| `is_time_bound` | True when the grant carries an expiry in any of its three forms | Derived |
| `expiration_form` | How the expiry was expressed: duration_days, duration_hours, end_date_time, or none | Derived |
| `azure_expiration_duration` | The exact ISO 8601 duration string the provider builds and sends, such as P30D or PT8H, or null when the expiry is an absolute end date or the grant is permanent | Derived |
| `has_schedule` | True when the caller supplied a schedule block at all | Derived |
| `has_justification` | True when a justification was recorded | Derived |
| `has_ticket` | True when change-ticket metadata was recorded | Derived |
| `principal_holds_the_role_without_activating` | Constant true | Constant |
| `active_assignment_is_the_only_pim_option_for_non_human_principals` | Constant true | Constant |
| `abac_conditions_require_the_eligible_sibling` | Constant true | Constant |
| `changing_any_input_revokes_and_regrants_access` | Constant true | Constant |
| `destroy_sends_a_pim_admin_remove_request` | Constant true | Constant |
| `removal_is_retried_until_the_minimum_active_duration_elapses` | Constant true | Constant |
| `recorded_schedule_times_are_frozen_in_state` | Constant true | Constant |
| `durations_are_re_read_from_azure_on_every_refresh` | Constant true, and the exception to the field above | Constant |
| `disappearance_of_the_assignment_is_detected_as_a_recreate` | Constant true, and the answer to what happens when a schedule lapses | Constant |
| `only_direct_member_assignments_are_managed` | Constant true | Constant |
| `request_history_retention_days` | Constant 45 | Passthrough |
| `pim_policy_can_reject_a_request_this_module_accepts` | Constant true | Constant |
| `requires_entra_id_p2_licensing` | Constant true | Constant |
| `this_module_ships_no_tags_variable` | Constant true | Constant |

## Provider gotchas

- **Every input is force-new** — `scope`, `role_definition_id`, `principal_id`, `justification`, `schedule`, and
  `ticket` all replace the assignment on change. The resource has no in-place update, so the module's timeouts
  tail omits `update`.
- Within `schedule.expiration`, supply at most one of `duration_days`, `duration_hours`, or `end_date_time`;
  the module enforces this at parse time.
- Leaving `schedule` null creates a **permanent** active assignment -- and so does supplying a `schedule` that carries only `start_date_time`, an `expiration` block that sets nothing, or `duration_days = 0` / `duration_hours = 0`. The provider initialises the request to `NoExpiration` **before** reading your schedule and only replaces it when a duration field is **non-zero**, so a zero is indistinguishable from unset. To time-bound the grant you must set a non-zero `duration_days`, a non-zero `duration_hours`, or an `end_date_time`.

## Design decisions

- Per this module suite's single-primary-resource rule, this module owns only the active assignment and
  references the scope, role, and principal by id.
- The `schedule` and `ticket` blocks are deeply typed; the expiration-exclusivity is validated at parse time.
- This resource does not support tags, so the universal tail is timeouts only (create/read/delete — no update).
