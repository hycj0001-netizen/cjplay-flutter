/// Lightweight renderer for the subset of Markdown GitHub release bodies use.
library;
///
/// The original's 版本更新 dialog shows readable notes; our first cut dumped
/// the raw `body` string, leaving `### Added` / `- item` / `**bold**` markers
/// on screen. Pulling in flutter_markdown for a few constructs is overkill, so
/// this parses just what our own CHANGELOG emits: ATX headings, dash/star
/// bullets, plain paragraphs, blank-line spacing, and inline bold/code/links.
///
/// Everything is a pure function of the source string, so the parse step can
/// be tested without a widget tree.

import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// One rendered block of a release body.
enum ReleaseNoteKind { heading, bullet, paragraph }

class ReleaseNoteBlock {
  const ReleaseNoteBlock(this.kind, this.text);

  final ReleaseNoteKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is ReleaseNoteBlock && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);
}

/// Split a release body into heading / bullet / paragraph blocks.
///
/// Lines are trimmed; blank lines are dropped (spacing comes from the widget
/// layout). A leading `### ` / `## ` / `# ` becomes a heading, a leading
/// `- ` / `* ` becomes a bullet, everything else is a paragraph line.
List<ReleaseNoteBlock> parseReleaseNotes(String body) {
  final blocks = <ReleaseNoteBlock>[];
  for (final rawLine in body.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(line);
    if (heading != null) {
      blocks.add(ReleaseNoteBlock(ReleaseNoteKind.heading, heading.group(2)!));
      continue;
    }

    final bullet = RegExp(r'^[-*]\s+(.+)$').firstMatch(line);
    if (bullet != null) {
      blocks.add(ReleaseNoteBlock(ReleaseNoteKind.bullet, bullet.group(1)!));
      continue;
    }

    blocks.add(ReleaseNoteBlock(ReleaseNoteKind.paragraph, line));
  }
  return blocks;
}

final RegExp _inlineMarkdown = RegExp(
  r'(\*\*(.+?)\*\*|`(.+?)`|\[([^\]]+)\]\(([^)]+)\))',
);

/// Turn inline Markdown into styled spans: `**bold**`, `` `code` ``,
/// `[label](url)` (shown as label + url, since notes are read offline and the
/// dialog already has explicit browser actions). Unknown markers stay literal.
List<InlineSpan> buildNoteSpans(String text, TextStyle base) {
  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in _inlineMarkdown.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start), style: base));
    }
    final bold = match.group(2);
    final code = match.group(3);
    final linkLabel = match.group(4);
    final linkUrl = match.group(5);
    if (bold != null) {
      spans.add(TextSpan(
        text: bold,
        style: base.copyWith(fontWeight: FontWeight.w700),
      ));
    } else if (code != null) {
      spans.add(TextSpan(
        text: code,
        style: base.copyWith(
          fontFamily: 'monospace',
          color: LcbColors.primaryDim,
          backgroundColor: LcbColors.hover,
        ),
      ));
    } else if (linkLabel != null && linkUrl != null) {
      spans.add(TextSpan(
        text: '$linkLabel ($linkUrl)',
        style: base.copyWith(color: LcbColors.primary),
      ));
    }
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: base));
  }
  return spans;
}

/// The notes block used by the update dialog on both desktop and phone.
Widget releaseNotesView(String body) {
  final blocks = parseReleaseNotes(body);
  if (blocks.isEmpty) return const SizedBox.shrink();

  final bodyStyle = TextStyle(fontSize: LcbType.bodyLarge, color: LcbColors.text);
  final headingStyle = TextStyle(
    fontSize: LcbType.bodyLarge,
    fontWeight: FontWeight.w700,
    color: LcbColors.text,
  );

  TextSpan styled(String text, TextStyle style) =>
      TextSpan(style: style, children: buildNoteSpans(text, style));

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final block in blocks)
        Padding(
          padding: EdgeInsets.only(
            top: block.kind == ReleaseNoteKind.heading ? 8 : 2,
          ),
          child: switch (block.kind) {
            ReleaseNoteKind.heading => Text.rich(styled(block.text, headingStyle)),
            ReleaseNoteKind.bullet => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
padding: const EdgeInsets.only(top: 7, right: 6),
                    child: Icon(Icons.circle, size: 4, color: LcbColors.text),
                  ),
                  Expanded(child: Text.rich(styled(block.text, bodyStyle))),
                ],
              ),
            ReleaseNoteKind.paragraph => Text.rich(styled(block.text, bodyStyle)),
          },
        ),
    ],
  );
}
