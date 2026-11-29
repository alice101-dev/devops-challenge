resource "aws_iam_user" "this" {
  #checkov:skip=CKV_AWS_273:Legacy, only for claims-reports-uploader. Do not use for anything new (risk #7 in notes/01-takeover.md).
  name = var.name

  tags = var.tags
}

resource "aws_iam_access_key" "this" {
  user = aws_iam_user.this.name
}

data "aws_iam_policy_document" "bucket" {
  statement {
    effect    = "Allow"
    actions   = ["s3:*"]
    resources = [var.bucket_arn, "${var.bucket_arn}/*"]
  }
}

resource "aws_iam_user_policy" "bucket" {
  name   = "${var.name}-bucket"
  user   = aws_iam_user.this.name
  policy = data.aws_iam_policy_document.bucket.json
}
