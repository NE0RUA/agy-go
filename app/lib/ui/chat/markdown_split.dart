// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

/// Splits long or streaming Markdown at safe top-level block boundaries so
/// already-completed paragraphs, headings, and code blocks stay frozen inside
/// cached `RepaintBoundary` subtrees while only the active [tail] re-parses.
class MarkdownBlockSplit {
  const MarkdownBlockSplit({
    required this.settled,
    required this.tail,
  });

  final List<String> settled;
  final String tail;

  static const _minChunkChars = 48;
  static final _refDefRe = RegExp(r'^\s{0,3}\[[^\]]+\]:\s');
  static final _fenceOpenRe = RegExp(r'^\s{0,3}(`{3,}|~{3,})(.*)$');
  static final _listItemRe = RegExp(r'^\s{0,3}(?:[-*+]|\d{1,4}[.)])\s');

  static MarkdownBlockSplit split(
    String source, {
    required bool streaming,
  }) {
    if (source.isEmpty) {
      return const MarkdownBlockSplit(settled: [], tail: '');
    }
    // Keep reference links & footnotes whole across the entire document.
    if (source.contains('[^')) {
      return MarkdownBlockSplit(settled: const [], tail: source);
    }

    final normalized =
        source.contains('\r\n') ? source.replaceAll('\r\n', '\n') : source;
    final lines = normalized.split('\n');

    for (final line in lines) {
      if (_refDefRe.hasMatch(line)) {
        return MarkdownBlockSplit(settled: const [], tail: source);
      }
    }

    final rawBlocks = <String>[];
    final current = <String>[];

    String? fenceChar;
    var fenceLen = 0;
    var inDisplayMath = false;
    var unclosedDetails = false;

    void flushCurrent() {
      if (current.isEmpty) return;
      final text = current.join('\n').trim();
      current.clear();
      if (text.isNotEmpty) {
        rawBlocks.add(text);
      }
    }

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (fenceChar != null) {
        current.add(line);
        if (_isClosingFence(trimmed, fenceChar, fenceLen)) {
          fenceChar = null;
          fenceLen = 0;
        }
        i++;
        continue;
      }

      if (inDisplayMath) {
        current.add(line);
        if (trimmed == r'$$' || trimmed.endsWith(r'$$')) {
          inDisplayMath = false;
        }
        i++;
        continue;
      }

      final openMatch = _fenceOpenRe.firstMatch(line);
      if (openMatch != null) {
        final marker = openMatch.group(1)!;
        final info = openMatch.group(2) ?? '';
        // Backtick info strings cannot contain unescaped backticks in CommonMark.
        if (!(marker.startsWith('`') && info.contains('`'))) {
          fenceChar = marker[0];
          fenceLen = marker.length;
          current.add(line);
          i++;
          continue;
        }
      }

      if (trimmed.startsWith(r'$$')) {
        // Standalone `$$` on a line or unclosed `$$...` starts multi-line math.
        final after = trimmed.substring(2);
        if (!after.contains(r'$$')) {
          inDisplayMath = true;
        }
        current.add(line);
        i++;
        continue;
      }

      final lower = trimmed.toLowerCase();
      if (lower.contains('<details')) unclosedDetails = true;
      if (lower.contains('</details>')) unclosedDetails = false;

      if (trimmed.isEmpty && !unclosedDetails) {
        // Peek ahead to next non-empty line to verify safe boundary.
        var j = i + 1;
        while (j < lines.length && lines[j].trim().isEmpty) {
          j++;
        }
        if (j < lines.length && current.isNotEmpty) {
          final nextLine = lines[j];
          final nextTrimmed = nextLine.trim();
          final prevTrimmed = _lastNonEmptyTrimmed(current);
          final indentedContinuation =
              nextLine.startsWith('  ') || nextLine.startsWith('\t');
          final blockquoteCont =
              (prevTrimmed?.startsWith('>') ?? false) &&
              nextTrimmed.startsWith('>');
          final listCont =
              _blockContainsListItem(current) &&
              _listItemRe.hasMatch(nextLine);
          final nextSetextUnderline =
              nextTrimmed.isNotEmpty &&
              (RegExp(r'^=+$').hasMatch(nextTrimmed) ||
                  RegExp(r'^-+$').hasMatch(nextTrimmed));

          if (!indentedContinuation &&
              !blockquoteCont &&
              !listCont &&
              !nextSetextUnderline) {
            flushCurrent();
            i = j;
            continue;
          }
        }
      }

      current.add(line);
      i++;
    }
    flushCurrent();

    if (rawBlocks.length <= 1) {
      return MarkdownBlockSplit(settled: const [], tail: source);
    }

    // Merge tiny leading blocks (< _minChunkChars, e.g. standalone headings)
    // with the next settled block, never pulling a completed block into the
    // trailing block so settled fences/lists/math stay isolated cleanly.
    final settledRaw = rawBlocks.sublist(0, rawBlocks.length - 1);
    final tailBlock = rawBlocks.last;
    final mergedSettled = <String>[];
    String? pendingPrefix;
    for (var k = 0; k < settledRaw.length; k++) {
      final block = settledRaw[k];
      final combined =
          pendingPrefix == null ? block : '$pendingPrefix\n\n$block';
      final isLastSettled = k == settledRaw.length - 1;
      if (!isLastSettled && combined.length < _minChunkChars) {
        pendingPrefix = combined;
      } else {
        mergedSettled.add(combined);
        pendingPrefix = null;
      }
    }
    if (pendingPrefix != null) {
      mergedSettled.add(pendingPrefix);
    }

    if (mergedSettled.isEmpty) {
      return MarkdownBlockSplit(settled: const [], tail: source);
    }

    return MarkdownBlockSplit(
      settled: List<String>.unmodifiable(mergedSettled),
      tail: tailBlock,
    );
  }

  static bool _isClosingFence(String trimmed, String char, int minLen) {
    if (trimmed.length < minLen || !trimmed.startsWith(char)) return false;
    for (var idx = 0; idx < trimmed.length; idx++) {
      if (trimmed[idx] != char) return false;
    }
    return true;
  }

  static String? _lastNonEmptyTrimmed(List<String> lines) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final t = lines[i].trim();
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  static bool _blockContainsListItem(List<String> lines) {
    for (var i = lines.length - 1; i >= 0; i--) {
      final t = lines[i].trim();
      if (t.isEmpty) continue;
      if (_listItemRe.hasMatch(lines[i])) return true;
      // Stop looking back once we hit a heading or fence.
      if (t.startsWith('#') || t.startsWith('```') || t.startsWith('~~~')) {
        return false;
      }
    }
    return false;
  }
}
