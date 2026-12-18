import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ccxgui/models/settings_model.dart';
import 'package:ccxgui/utils/constants.dart';

/// Guards the GUI against drifting out of sync with the CCExtractor CLI.
///
/// The GUI drives ccextractor entirely through CLI arguments, so a flag that
/// the core renames or drops turns into a runtime failure rather than a build
/// error: ccextractor exits 7 (EXIT_MALFORMED_PARAMETER) on an unknown
/// argument, which aborts the whole extraction run.
///
/// That is not hypothetical. Before the binaries were refreshed to v0.96.6 the
/// bundled ccextractor was a September 2025 build (1c7e2a0, which reports
/// 0.94), and `paramsLookUpMap` already emitted two flags it did not accept
/// (`--ttxtforcelatin` and `-L`).

/// Resolves a ccextractor that can actually be executed here, preferring the
/// binary this repo ships over whatever happens to be installed.
///
/// Returns null when neither is runnable — the bundled Linux binary needs
/// system libraries (libgpac16, libtesseract5, libavcodec60) that a stock CI
/// runner does not have, and it cannot run at all on a non-Linux host.
String? _runnableCcextractor() {
  final candidates = [
    if (Platform.isWindows)
      '.\\ccextractorwinfull.exe'
    else
      './ccextractor', // bundled, the binary that actually ships
    'ccextractor', // fall back to PATH
  ];

  for (final candidate in candidates) {
    try {
      final result = Process.runSync(candidate, ['--help']);
      if (result.exitCode == 0 && result.stdout.toString().contains('--out')) {
        return candidate;
      }
    } catch (_) {
      // Not present, or present but unable to load its shared libraries.
    }
  }
  return null;
}

/// Whether [help] documents [flag] as a real argument.
///
/// Matches on token boundaries so `--tpage` is not satisfied by `--tpages-all`,
/// and tolerates the two shapes the help text uses: `-L, --list-tracks` for
/// short aliases and `--input <format>` for flags the GUI emits as `--input=`.
bool _helpDocuments(String help, String flag) {
  final name = flag.endsWith('=') ? flag.substring(0, flag.length - 1) : flag;
  return RegExp('(^|[\\s,])${RegExp.escape(name)}([\\s,=]|\$)', multiLine: true)
      .hasMatch(help);
}

/// The enum values clap documents for [flag], e.g. {'ts', 'ps', ...}.
///
/// Reads the `Possible values:` block that follows the flag's declaration and
/// stops at the next flag or section heading.
Set<String> _possibleValues(String help, String flag) {
  final lines = help.split('\n');
  final start =
      lines.indexWhere((line) => line.trimLeft().startsWith('$flag '));
  if (start == -1) return {};

  final values = <String>{};
  // The colon is optional: every value carries a description except
  // `- simple-xml`, which clap prints bare.
  final valueLine = RegExp(r'^\s+- ([A-Za-z0-9][A-Za-z0-9-]*)(?::|\s*$)');
  for (final line in lines.skip(start + 1)) {
    // Next flag, or a new section heading such as "Output Formats:".
    if (line.trimLeft().startsWith('--') || RegExp(r'^\S').hasMatch(line)) {
      break;
    }
    final match = valueLine.firstMatch(line);
    if (match != null) values.add(match.group(1)!);
  }
  return values;
}

void main() {
  test('every flag the GUI can emit is accepted by the CCExtractor CLI', () {
    final binary = _runnableCcextractor();
    if (binary == null) {
      // Deliberately loud: a silently-skipped parity check rots into a test
      // everyone assumes is running. See the note in _runnableCcextractor.
      print('!! SKIPPED: no runnable ccextractor found.\n'
          '!! The bundled Linux binary needs libgpac16 / libtesseract5 /\n'
          '!! libavcodec60, which a stock CI runner does not provide.\n'
          '!! Install ccextractor (or its runtime libs) to enforce this check.');
      return;
    }

    print('checking ${SettingsModel.paramsLookUpMap.length} flags against '
        '$binary');
    final help = Process.runSync(binary, ['--help']).stdout.toString();

    final unknown = SettingsModel.paramsLookUpMap.entries
        .where((entry) => entry.value.isNotEmpty)
        .where((entry) => !_helpDocuments(help, entry.value))
        .map((entry) => '${entry.key} -> ${entry.value}')
        .toList();

    expect(
      unknown,
      isEmpty,
      reason: 'These settings map to flags $binary does not accept. '
          'ccextractor exits 7 on an unknown argument, so each one breaks '
          'every extraction run when the user enables that setting.',
    );
  });

  test('GUI format dropdowns match the CCExtractor CLI exactly', () {
    final binary = _runnableCcextractor();
    if (binary == null) {
      print('!! SKIPPED: no runnable ccextractor found.');
      return;
    }

    final help = Process.runSync(binary, ['--help']).stdout.toString();

    // Compares both directions on purpose. A value the CLI dropped makes every
    // run fail with EXIT_MALFORMED_PARAMETER; a value the CLI gained but the
    // GUI never lists is silently unreachable, which is how --input=scc went
    // missing in the first place.
    void expectMatches(String flag, List<String> guiFormats) {
      final supported = _possibleValues(help, flag);
      expect(supported, isNotEmpty,
          reason: 'Could not parse the possible values for $flag out of '
              '--help. The help layout changed, so this check is no longer '
              'verifying anything.');
      expect(
        guiFormats.where((format) => format != 'auto/default').toSet(),
        supported,
        reason: 'The $flag dropdown has drifted from what $binary accepts.',
      );
    }

    expectMatches('--input', inputFormats);
    expectMatches('--out', outputFormats);
  });

  // Runs everywhere, including CI, with no binary required.
  test('every setting resolves to a flag in getParamsList', () {
    // getParamsList looks up paramsLookUpMap[field]! — an unmapped field is a
    // null-check crash the moment a user enables that setting. Two String
    // fields are exempt because getParamsList special-cases them into a bare
    // value flag (`--utf8`, `--ru1`) instead of `--encoder utf8`.
    const handledWithoutMapping = {'encoder', 'rollUp'};

    final unmapped = SettingsModel()
        .toJson()
        .entries
        .where((entry) => !handledWithoutMapping.contains(entry.key))
        .where((entry) => !SettingsModel.paramsLookUpMap.containsKey(entry.key))
        .map((entry) => entry.key)
        .toList();

    expect(
      unmapped,
      isEmpty,
      reason: 'These SettingsModel fields have no entry in paramsLookUpMap '
          'and are not special-cased in getParamsList, so enabling them '
          'throws a null-check error.',
    );
  });
}
