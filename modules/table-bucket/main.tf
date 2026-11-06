resource "aws_s3tables_table_bucket" "this" {
  count = var.create ? 1 : 0

  region = var.region

  name                      = var.table_bucket_name
  encryption_configuration  = var.encryption_configuration
  maintenance_configuration = var.maintenance_configuration

  tags = var.tags
}

resource "aws_s3tables_table_bucket_policy" "this" {
  count = var.create && var.create_table_bucket_policy ? 1 : 0

  region = var.region

  resource_policy  = var.table_bucket_policy != null ? var.table_bucket_policy : data.aws_iam_policy_document.table_bucket_policy[0].json
  table_bucket_arn = aws_s3tables_table_bucket.this[0].arn
}

data "aws_iam_policy_document" "table_bucket_policy" {
  count = var.create && var.create_table_bucket_policy && var.table_bucket_policy == null ? 1 : 0

  source_policy_documents   = var.table_bucket_source_policy_documents
  override_policy_documents = var.table_bucket_override_policy_documents

  dynamic "statement" {
    for_each = var.table_bucket_policy_statements

    content {
      sid           = try(statement.value.sid, null)
      actions       = try(statement.value.actions, null)
      not_actions   = try(statement.value.not_actions, null)
      effect        = try(statement.value.effect, null)
      resources     = try(statement.value.resources, ["${aws_s3tables_table_bucket.this[0].arn}/table/*"])
      not_resources = try(statement.value.not_resources, null)

      dynamic "principals" {
        for_each = try(statement.value.principals, [])

        content {
          type        = principals.value.type
          identifiers = principals.value.identifiers
        }
      }

      dynamic "not_principals" {
        for_each = try(statement.value.not_principals, [])

        content {
          type        = not_principals.value.type
          identifiers = not_principals.value.identifiers
        }
      }

      dynamic "condition" {
        for_each = try(statement.value.conditions, [])

        content {
          test     = condition.value.test
          values   = condition.value.values
          variable = condition.value.variable
        }
      }
    }
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# Add aws_s3tables_namespace resource
# This ensures namespaces are created before tables
# ─────────────────────────────────────────────────────────────────────────────

# Modified by Mocktar — Namespace support
# Namespaces must exist before tables can reference them.
# Accepts a list of namespace names and creates one resource per name.
resource "aws_s3tables_namespace" "this" {
  for_each = { for ns in var.namespaces : ns => ns if var.create }

  region = var.region

  namespace        = each.value
  table_bucket_arn = aws_s3tables_table_bucket.this[0].arn
}
resource "aws_s3tables_table" "this" {
  for_each = { for k, v in var.tables : k => v if var.create }

  region = var.region

  format                    = each.value.format
  name                      = try(each.value.table_name, each.key)
  namespace                 = each.value.namespace
  table_bucket_arn          = aws_s3tables_table_bucket.this[0].arn
  encryption_configuration  = try(each.value.encryption_configuration, null)
  maintenance_configuration = try(each.value.maintenance_configuration, null)
  tags                      = merge(var.tags, try(each.value.tags, {}))

  dynamic "metadata" {
    for_each = try([each.value.metadata], [])
    content {

      dynamic "iceberg" {
        for_each = try([metadata.value.iceberg], [])
        content {

          dynamic "schema" {
            for_each = try([iceberg.value.schema], [])
            content {

              dynamic "field" {
                for_each = try(schema.value.field, [])
                content {

                  name     = try(field.value.name, field.key)
                  type     = field.value.type
                  required = try(field.value.required, null)
                }
              }
            }
          }
        }
      }
    }
  }
  # Added by Mocktar — Ensure tables depend on namespaces
  depends_on = [aws_s3tables_namespace.this]
}

resource "aws_s3tables_table_policy" "this" {
  for_each = { for k, v in var.tables : k => v if var.create && try(v.create_table_policy, false) }

  region = var.region

  name             = aws_s3tables_table.this[each.key].name
  namespace        = each.value.namespace
  resource_policy  = data.aws_iam_policy_document.table_policy[each.key].json
  table_bucket_arn = aws_s3tables_table_bucket.this[0].arn
}

data "aws_iam_policy_document" "table_policy" {
  for_each = { for k, v in var.tables : k => v.policy_statements if var.create && try(v.create_table_policy, false) }

  dynamic "statement" {
    for_each = each.value

    content {
      sid         = try(statement.value.sid, null)
      actions     = try(statement.value.actions, null)
      not_actions = try(statement.value.not_actions, null)
      effect      = try(statement.value.effect, null)
      resources   = [aws_s3tables_table.this[each.key].arn]

      dynamic "principals" {
        for_each = try(statement.value.principals, [])

        content {
          type        = principals.value.type
          identifiers = principals.value.identifiers
        }
      }

      dynamic "not_principals" {
        for_each = try(statement.value.not_principals, [])

        content {
          type        = not_principals.value.type
          identifiers = not_principals.value.identifiers
        }
      }

      dynamic "condition" {
        for_each = try(statement.value.conditions, [])

        content {
          test     = condition.value.test
          values   = condition.value.values
          variable = condition.value.variable
        }
      }
    }
  }
}

# Modified by Mocktar
# Added table bucket replication — replicates ALL tables in the bucket
resource "aws_s3tables_table_bucket_replication" "this" {
  count = var.create && var.enable_table_bucket_replication && var.table_bucket_replication_role_arn != null ? 1 : 0

  table_bucket_arn = aws_s3tables_table_bucket.this[0].arn
  role             = var.table_bucket_replication_role_arn

  rule {
    destination {
      destination_table_bucket_arn = var.table_bucket_replication_destination_arn
    }
  }

  depends_on = [aws_s3tables_table_bucket.this]
}

# Modified by Mocktar
# Added per-table replication — creates a replication resource for each table
resource "aws_s3tables_table_replication" "this" {
  for_each = { for k, v in var.tables : k => v if var.create && var.enable_table_replication && var.table_replication_role_arn != null }

  table_arn = aws_s3tables_table.this[each.key].arn
  role      = var.table_replication_role_arn

  rule {
    destination {
      destination_table_bucket_arn = var.table_replication_destination_arn
    }
  }

  depends_on = [aws_s3tables_table.this]
}
