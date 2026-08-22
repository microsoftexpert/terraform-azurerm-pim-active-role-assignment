###############################################################################
# Keystone -- azurerm_pim_active_role_assignment
#
#   THIS RESOURCE HANDS OUT ACCESS, AND IT HANDS IT OUT NOW.
#
#   An ACTIVE PIM assignment means the principal holds the role from the moment
#   the request is processed, without activating anything, without approval,
#   without a justification prompt and without an MFA challenge. Microsoft's own
#   wording: "Active - User doesn't have to perform any action to use the role."
#   Its counterpart, azurerm_pim_eligible_role_assignment, grants only the
#   ELIGIBILITY to activate the role on demand, which is the just-in-time model
#   PIM exists to provide. Microsoft's deployment guidance is blunt about the
#   difference: "Keep zero permanently active assignments for roles other than
#   your emergency access accounts."
#
#   THERE IS NO SECURE DEFAULT AVAILABLE HERE, AND THE EMPTY CALL IS THE
#   DANGEROUS ONE. Omitting `schedule` does not mean "unset" -- the provider
#   builds an expiration of type NoExpiration before it looks at the caller's
#   schedule at all, so the minimal three-argument call produces a PERMANENT
#   standing grant with no end date. This module cannot make the empty call safe
#   because there is no shorter way to express a time-bounded assignment than to
#   write the schedule out. It compensates three ways instead: `schedule` is
#   documented here as the field that decides permanence rather than as an
#   optional extra; an `expiration` block that sets none of its three fields is
#   REJECTED, because that is the shape a caller writes when they believe they
#   have bounded the assignment and have not; and `is_permanent_active_assignment`
#   is emitted so the fact is visible in outputs rather than inferred from an
#   absent block.
#
#   REPLACEMENT IS REVOCATION. Every argument on this resource is ForceNew, so
#   any change at all -- even correcting a typo in the justification -- destroys
#   the assignment and creates a new one. Destroy sends a real PIM AdminRemove
#   request, so the principal loses the role for the gap between the two.
#
#   PLATFORM PREREQUISITE, NOT A PROVIDER ONE: PIM requires Microsoft Entra ID
#   P2 or Entra ID Governance licensing. Nothing in the schema knows that.
###############################################################################

variable "scope" {
  description = <<-EOT
    Scope the role is granted at: a subscription, a resource group, a resource, or a management group.
    IMMUTABLE -- changing it revokes the assignment and creates a new one.

    THE SCOPE IS HALF THE GRANT. The same role_definition_id at a subscription reaches every resource group
    and resource inside it; at one resource group it reaches only that group. Neither the role name nor this
    module's plan diff makes that difference obvious, so scope_kind is emitted as an output.

    The provider accepts a management group ID, a subscription ID, a resource group ID, any resource ID that
    parses as an Azure Resource Manager path containing a subscription, a billing enrollment account ID, or a
    Microsoft.Subscription provider path. Every accepted form is a path beginning with "/subscriptions/" or
    "/providers/", which is what this module checks. Note it validates the SHAPE only -- whether the scope
    exists, and whether the caller may assign there, are answered by Azure at apply.

    Microsoft notes that on the portal's access-control page eligible assignments cannot be created at
    RESOURCE scope, only at management group, subscription and resource group. Active assignments such as
    this one do not carry that restriction, which is a reason a resource-scoped grant ends up active when the
    intent was just-in-time.
  EOT
  type        = string

  validation {
    condition     = startswith(var.scope, "/subscriptions/") || startswith(var.scope, "/providers/")
    error_message = "scope must be a scope path beginning with \"/subscriptions/\" or \"/providers/\" -- for example \"/subscriptions/SUB\", \"/subscriptions/SUB/resourceGroups/RG\", a full resource ID, or \"/providers/Microsoft.Management/managementGroups/MG\". Every form the provider accepts begins with one of those two prefixes."
  }

  validation {
    condition     = trimspace(var.scope) == var.scope && var.scope != ""
    error_message = "scope must not be empty or carry leading or trailing whitespace. The provider forwards the string to a resource-ID parser that does not trim it, and the same untrimmed value is later compared against what Azure returns when the provider searches for this assignment on refresh."
  }
}

variable "role_definition_id" {
  description = <<-EOT
    The role being granted, as a FULLY QUALIFIED Azure Resource ID -- not a bare GUID, and not a role name.
    IMMUTABLE -- changing it revokes the assignment and creates a new one.

    THE PROVIDER APPLIES NO VALIDATION TO THIS FIELD AT ALL, and a bare GUID fails in a way that is hard to
    read. This resource has no server-side identifier of its own: on every refresh the provider lists the PIM
    schedules at the scope and matches one whose role definition ID equals this string, and Azure returns that
    field as a full Resource ID. A bare GUID therefore never matches, so the assignment reads as gone and the
    next plan proposes to create it again. The check below rejects that shape.

    Accepted forms, all of which this module allows:
      /subscriptions/SUB/providers/Microsoft.Authorization/roleDefinitions/GUID
      /providers/Microsoft.Authorization/roleDefinitions/GUID
      /providers/Microsoft.Management/managementGroups/MG/providers/Microsoft.Authorization/roleDefinitions/GUID

    Wire this from the sibling role-definition module's `role_definition_resource_id` output, not its
    `role_definition_id` output, which is the bare GUID.

    THE ROLE'S OWN CONTENT IS NOT VISIBLE HERE. Whether this ID names Reader or Owner is one GUID's
    difference in a plan diff. This module reports the GUID and the scope; it does not read the role
    definition, so it cannot tell you what was granted.
  EOT
  type        = string

  validation {
    condition     = !can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", trimspace(var.role_definition_id)))
    error_message = "role_definition_id looks like a bare GUID. Pass the fully qualified Resource ID instead, for example \"/subscriptions/SUB/providers/Microsoft.Authorization/roleDefinitions/GUID\". A bare GUID is accepted by the provider and by Terraform, and then never matches the value Azure returns when the assignment is refreshed, so the resource silently reads as missing on every plan."
  }

  validation {
    condition     = can(regex("^.*/providers/microsoft[.]authorization/roledefinitions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", lower(trimspace(var.role_definition_id))))
    error_message = "role_definition_id must end with \"/providers/Microsoft.Authorization/roleDefinitions/GUID\". The check is anchored to that exact resource type so a role ASSIGNMENT ID or a role management POLICY ID -- both of which live under Microsoft.Authorization and look similar -- is rejected rather than sent."
  }
}

variable "principal_id" {
  description = <<-EOT
    Object ID of the principal receiving the role: a user, a group, a service principal, or a managed
    identity. IMMUTABLE -- changing it revokes the assignment and creates a new one.

    This is the Entra object ID, not an application (client) ID, not a UPN and not a display name. For a
    managed identity it is the identity's principal_id, not the identity's Azure Resource ID.

    THE PLATFORM REASON THIS RESOURCE EXISTS: Microsoft documents that eligible assignments cannot be created
    for applications, service principals or managed identities, "because they can't perform the activation
    steps". For a non-human principal an ACTIVE assignment is the only PIM assignment available, so a
    permanent grant here is sometimes unavoidable rather than careless. For a human principal it usually is
    not, and the eligible sibling should be preferred.

    The provider validates this with a UUID reader that requires exactly 36 characters, hyphens in positions
    9, 14, 19 and 24, and hexadecimal elsewhere; it checks neither version nor variant bits. The check below
    mirrors that exactly.

    Creation retries on a SubjectNotFound error from Entra, because a principal created moments earlier may
    not have replicated yet. A brand-new service principal is expected to take a few attempts, not to fail.
  EOT
  type        = string

  validation {
    condition     = !startswith(trimspace(var.principal_id), "/")
    error_message = "principal_id looks like a Resource ID. Pass the principal's Entra OBJECT ID -- a bare GUID. The Resource ID of a user-assigned identity is a different value from its principal_id; use the identity module's principal_id output."
  }

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.principal_id))
    error_message = "principal_id must be a GUID such as \"00000000-0000-0000-0000-000000000000\". This mirrors the provider's UUID check exactly: 36 characters, hyphens at the four fixed positions, hexadecimal elsewhere, upper or lower case."
  }
}

variable "justification" {
  description = <<-EOT
    Free text recorded with the assignment request and shown in the PIM audit history. The provider applies
    no validation and no length limit; anything is accepted.

    IMMUTABLE, AND THAT COSTS MORE THAN IT LOOKS. This field is ForceNew, so editing the wording -- fixing a
    typo, updating a ticket reference in the prose -- revokes the assignment and requests it again. The
    principal loses the role in between. Write it once, correctly.

    IT ALSO STOPS BEING READ BACK. The provider recovers this value from the underlying PIM request object,
    and the source notes those "expire after 45 days, so after this time we can only partially populate the
    resource attributes from the Schedule". After that window the justification in state is whatever was last
    written there; Azure is no longer consulted for it.

    Worth setting anyway. An active assignment carries no approval record and no activation event, so this
    string and the ticket block are the only account of why the grant exists.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.justification == null ? true : trimspace(var.justification) != ""
    error_message = "justification must not be empty or whitespace when supplied. Omit the variable entirely rather than passing \"\": the field is Optional and Computed, so an empty string is indistinguishable from an unset one to the provider, and it records nothing while looking as though it recorded something."
  }
}

variable "schedule" {
  description = <<-EOT
    WHEN THE GRANT STARTS AND, MORE IMPORTANTLY, WHETHER IT EVER ENDS.

      schedule = {
        start_date_time = "2027-01-01T00:00:00Z"
        expiration      = { duration_days = 30 }   # or duration_hours, or end_date_time
      }

    LEAVING THIS NULL PRODUCES A PERMANENT ACTIVE ASSIGNMENT. So does supplying a schedule with only a
    start_date_time. The provider constructs an expiration of type NoExpiration up front and only replaces it
    when one of the three expiration fields carries a value, so permanence is what happens by default, not
    what happens when you ask for it. is_permanent_active_assignment reports the result.

    Within `expiration`, set exactly ONE of:
      duration_days   whole days, sent to Azure as an ISO 8601 duration such as P30D
      duration_hours  whole hours, sent as PT8H
      end_date_time   an absolute RFC 3339 instant, sent as an explicit end date
    The provider declares the three as mutually exclusive and rejects two at plan; this module checks the same
    rule so the message names the variable.

    A ZERO DURATION IS NOT ZERO -- IT IS FOREVER. The provider tests each duration against the Go zero value,
    so duration_days = 0 and duration_hours = 0 are indistinguishable from unset and fall through to
    NoExpiration. A negative value is not rejected either; it is formatted straight into the duration string
    as something like P-5D. Both are rejected below, because neither can express any intent.

    AN EXPIRATION BLOCK THAT SETS NOTHING IS ALSO REJECTED, for the same reason: it is the shape written by
    someone who believes they have time-bounded the grant. Permanence remains fully expressible -- omit
    `expiration`, or omit `schedule` altogether -- so nothing legal becomes unreachable.

    start_date_time defaults to the time Azure processes the request. It may be set in the future.

    THE RECORDED TIMES FREEZE IN STATE. The provider writes start_date_time and end_date_time into state only
    when they are not already there, deliberately, because Azure advances the returned values while the
    request is being processed and a persistent diff would result. The consequence is that once recorded, a
    schedule change made in the portal is never read back and never appears as drift. Durations are the
    exception: duration_days and duration_hours are re-parsed from Azure's ISO 8601 duration on every refresh.

    A LAPSED ASSIGNMENT IS STILL DETECTED, by a different route: when the schedule disappears from Azure the
    provider finds no matching record and marks the resource gone, so the next plan proposes to create it
    again rather than reporting no change. Expiry shows up as a recreate, not as a schedule diff.

    IMMUTABLE -- changing any field here revokes the assignment and requests a new one.
  EOT
  type = object({
    start_date_time = optional(string)
    expiration = optional(object({
      duration_days  = optional(number)
      duration_hours = optional(number)
      end_date_time  = optional(string)
    }))
  })
  default = null

  validation {
    condition = try(var.schedule.expiration, null) == null ? true : (
      length([for v in [var.schedule.expiration.duration_days, var.schedule.expiration.duration_hours, var.schedule.expiration.end_date_time] : v if v != null]) <= 1
    )
    error_message = "schedule.expiration must set at most one of: duration_days, duration_hours, end_date_time. The provider declares the three as mutually exclusive and would reject the combination itself; this check names the variable in the message. Note the provider's own precedence if the exclusivity were ever bypassed is days, then hours, then end date."
  }

  validation {
    condition = try(var.schedule.expiration, null) == null ? true : (
      length([for v in [var.schedule.expiration.duration_days, var.schedule.expiration.duration_hours, var.schedule.expiration.end_date_time] : v if v != null]) >= 1
    )
    error_message = "schedule.expiration was supplied with none of duration_days, duration_hours or end_date_time set. That produces a PERMANENT active assignment, silently: the provider only replaces its default NoExpiration when one of the three carries a value. If permanence is intended, say so by omitting the expiration block, or by omitting schedule entirely."
  }

  validation {
    condition     = try(var.schedule.expiration.duration_days, null) == null ? true : var.schedule.expiration.duration_days > 0
    error_message = "schedule.expiration.duration_days must be greater than zero. The provider compares the value against the Go zero value, so 0 is indistinguishable from unset and yields a permanent assignment, and a negative number is formatted into the duration string as P-nD rather than rejected."
  }

  validation {
    condition     = try(var.schedule.expiration.duration_hours, null) == null ? true : var.schedule.expiration.duration_hours > 0
    error_message = "schedule.expiration.duration_hours must be greater than zero. The provider compares the value against the Go zero value, so 0 is indistinguishable from unset and yields a permanent assignment, and a negative number is formatted into the duration string as PT-nH rather than rejected."
  }

  validation {
    condition     = try(var.schedule.expiration.duration_days, null) == null ? true : var.schedule.expiration.duration_days == floor(var.schedule.expiration.duration_days)
    error_message = "schedule.expiration.duration_days must be a whole number of days. The provider formats it with an integer verb into an ISO 8601 duration such as P30D, so a fractional value cannot survive the conversion."
  }

  validation {
    condition     = try(var.schedule.expiration.duration_hours, null) == null ? true : var.schedule.expiration.duration_hours == floor(var.schedule.expiration.duration_hours)
    error_message = "schedule.expiration.duration_hours must be a whole number of hours. The provider formats it with an integer verb into an ISO 8601 duration such as PT8H, so a fractional value cannot survive the conversion."
  }

  validation {
    condition     = try(var.schedule.expiration.end_date_time, null) == null ? true : can(timeadd(var.schedule.expiration.end_date_time, "0s"))
    error_message = "schedule.expiration.end_date_time must be an RFC 3339 timestamp including a UTC offset, for example \"2027-01-01T00:00:00Z\" or \"2027-01-01T00:00:00-05:00\". The provider passes the string through untouched and applies no format check, so a bare date such as \"2027-01-01\" reaches Azure and fails there."
  }

  validation {
    condition     = try(var.schedule.start_date_time, null) == null ? true : can(timeadd(var.schedule.start_date_time, "0s"))
    error_message = "schedule.start_date_time must be an RFC 3339 timestamp including a UTC offset, for example \"2027-01-01T00:00:00Z\". The provider applies no format check to this field; leave it null to have the grant begin when Azure processes the request."
  }
}

variable "ticket" {
  description = <<-EOT
    Change-ticket metadata recorded with the request and replayed on removal, so the PIM audit history shows
    which change authorised the grant and which one ended it.

      ticket = { number = "CHG0012345", system = "ServiceNow" }

    Free text on both fields; the provider validates neither and no correlation with any ticketing system is
    performed. Microsoft describes the equivalent PIM setting as "an information-only field. Correlation with
    information in any ticketing system isn't enforced."

    Both fields are sent whenever the block is present, so a field left unset is transmitted as an empty
    string rather than omitted. An entirely empty block therefore records a ticket with no content, which is
    why it is rejected below.

    On destroy the provider reads this back out of state and attaches it to the removal request, so the
    ticket appears on both ends of the assignment's life.

    IMMUTABLE -- changing either field revokes the assignment and requests a new one. Like `justification`,
    this stops being read back from Azure once the underlying request record ages out after 45 days.
  EOT
  type = object({
    number = optional(string)
    system = optional(string)
  })
  default = null

  validation {
    condition     = var.ticket == null ? true : (try(trimspace(var.ticket.number), "") != "" || try(trimspace(var.ticket.system), "") != "")
    error_message = "ticket must set at least one of number and system when the block is supplied. Both fields are sent to Azure whenever the block is present, so an empty block records an empty ticket rather than no ticket -- omit the variable instead."
  }

  validation {
    condition     = var.ticket == null ? true : (var.ticket.number == null ? true : trimspace(var.ticket.number) != "")
    error_message = "ticket.number must not be empty or whitespace when supplied. Omit the field rather than passing \"\"."
  }

  validation {
    condition     = var.ticket == null ? true : (var.ticket.system == null ? true : trimspace(var.ticket.system) != "")
    error_message = "ticket.system must not be empty or whitespace when supplied. Omit the field rather than passing \"\"."
  }
}

###############################################################################
# Universal tail
#   azurerm_pim_active_role_assignment exposes no `tags` argument -- confirmed
#   against the schema, which carries no tags attribute at any nesting level.
#   A PIM assignment is an authorization record, not a tracked ARM resource;
#   tag the resources at the target scope instead.
#
#   No ABAC condition either. The sibling azurerm_pim_eligible_role_assignment
#   carries `condition` and `condition_version`, and this resource does not, so
#   an active assignment made here cannot be narrowed by an attribute-based
#   access-control condition. If the grant needs to be conditioned, it has to be
#   made eligible instead, or written as a plain role assignment.
###############################################################################

variable "timeouts" {
  description = <<-EOT
    Optional per-operation timeouts as Go duration strings such as "30m". Leave null for the provider
    defaults, which are create 10m, read 5m and delete 10m.

    THERE IS NO UPDATE TIMEOUT, because there is no update: every argument is ForceNew and the resource is
    only ever created or destroyed. Terraform's object-type conversion SILENTLY DISCARDS a key that is not
    declared here, so `timeouts = { update = "30m" }` is accepted, dropped, and reported nowhere. This is the
    one place a wrong input to this module produces no signal at all.

    BE GENEROUS WITH DELETE. Removal is a PIM AdminRemove request, and Azure rejects it with
    ActiveDurationTooShort while the assignment is still newer than the minimum active duration. The provider
    retries at one-minute intervals until the delete timeout expires, so destroying an assignment shortly
    after creating it legitimately takes minutes. Create can also take longer than it looks, because it waits
    for the request to be processed and for a schedule record to appear before it returns.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    delete = optional(string)
  })
  default = null
}
