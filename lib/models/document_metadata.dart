/// Metadata extracted from an official Arabic letter/document.
class DocumentMetadata {
  const DocumentMetadata({
    required this.issueNumber,
    required this.issueDate,
    required this.subject,
    this.sender = '',
  });

  const DocumentMetadata.empty()
      : issueNumber = '',
        issueDate = '',
        subject = '',
        sender = '';

  /// Official reference/issue number (رقم العدد), e.g. `124/أ/2026`.
  final String issueNumber;

  /// Issue date (تاريخ الإصدار), normalized as `YYYY-MM-DD` when possible.
  final String issueDate;

  /// Subject of the official letter (موضوع الكتاب).
  final String subject;

  /// Optional issuing entity/sender detected in the header (not used in filename).
  final String sender;

  bool get isEmpty =>
      issueNumber.trim().isEmpty &&
      issueDate.trim().isEmpty &&
      subject.trim().isEmpty;

  DocumentMetadata copyWith({
    String? issueNumber,
    String? issueDate,
    String? subject,
    String? sender,
  }) {
    return DocumentMetadata(
      issueNumber: issueNumber ?? this.issueNumber,
      issueDate: issueDate ?? this.issueDate,
      subject: subject ?? this.subject,
      sender: sender ?? this.sender,
    );
  }

  factory DocumentMetadata.fromJson(Map<String, dynamic> json) {
    return DocumentMetadata(
      issueNumber: (json['issue_number'] ?? '').toString().trim(),
      issueDate: (json['issue_date'] ?? '').toString().trim(),
      subject: (json['subject'] ?? '').toString().trim(),
      sender: (json['sender'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'issue_number': issueNumber,
      'issue_date': issueDate,
      'subject': subject,
      'sender': sender,
    };
  }
}
