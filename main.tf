###############################################################################
# Keystone — azurerm_pim_active_role_assignment
###############################################################################

resource "azurerm_pim_active_role_assignment" "this" {
  scope              = var.scope
  role_definition_id = var.role_definition_id
  principal_id       = var.principal_id
  justification      = var.justification

  dynamic "schedule" {
    for_each = var.schedule != null ? [var.schedule] : []
    content {
      start_date_time = try(schedule.value.start_date_time, null)

      dynamic "expiration" {
        for_each = try(schedule.value.expiration, null) != null ? [schedule.value.expiration] : []
        content {
          duration_days  = try(expiration.value.duration_days, null)
          duration_hours = try(expiration.value.duration_hours, null)
          end_date_time  = try(expiration.value.end_date_time, null)
        }
      }
    }
  }

  dynamic "ticket" {
    for_each = var.ticket != null ? [var.ticket] : []
    content {
      number = try(ticket.value.number, null)
      system = try(ticket.value.system, null)
    }
  }

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}
