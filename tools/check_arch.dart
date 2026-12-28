// Architecture gate: run with `dart tools/check_arch.dart` (CI runs it).
//  * no lib/ file over [maxLines] (500)
//  * lib/domain/ must be pure Dart: no flutter / riverpod / dart:ui / dart:io / sqflite / upper layers
//  * lib/data/ must not import lib/application/ or lib/ui/
//  * lib/application/ must not import lib/ui/ or flutter UI widgets
//  * lib/ui/ must not import sqflite directly
import 'dart:io';

const maxLines = 500;

void main() {
  final problems = <String>[];
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    final path = f.path.replaceAll('\\', '/');
    final lines = f.readAsLinesSync();
    if (lines.length > maxLines) {
      problems.add('$path: ${lines.length} lines (max $maxLines)');
    }
    final imports = lines
        .map((l) => l.trim())
        .where((l) => l.startsWith('import ') || l.startsWith('export '));

    if (path.startsWith('lib/domain/')) {
      for (final i in imports) {
        if (i.contains('package:flutter') ||
            i.contains('package:flutter_riverpod') ||
            i.contains('package:sqflite') ||
            i.contains('dart:ui') ||
            i.contains('dart:io') ||
            i.contains('/data/') ||
            i.contains('/application/') ||
            i.contains('/ui/')) {
          problems.add('$path: domain violation -> $i');
        }
      }
    } else if (path.startsWith('lib/data/')) {
      for (final i in imports) {
        if (i.contains('/ui/') || i.contains('/application/')) {
          problems.add('$path: data imports upper layer -> $i');
        }
      }
    } else if (path.startsWith('lib/application/')) {
      for (final i in imports) {
        if (i.contains('/ui/') ||
            i.contains('package:flutter/material.dart') ||
            i.contains('package:flutter/widgets.dart')) {
          problems.add('$path: application imports UI -> $i');
        }
      }
    } else if (path.startsWith('lib/ui/')) {
      for (final i in imports) {
        if (i.contains('package:sqflite')) {
          problems.add('$path: ui imports sqflite directly -> $i');
        }
      }
    }
  }
  if (problems.isEmpty) {
    stdout.writeln('architecture OK (max $maxLines lines, strict layer boundaries)');
  } else {
    problems.forEach(stderr.writeln);
    exit(1);
  }
}
