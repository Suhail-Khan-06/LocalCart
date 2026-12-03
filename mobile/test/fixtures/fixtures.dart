import 'dart:convert';
import 'dart:io';

import 'package:localcart/core/utils/json.dart';

/// Loads a JSON response captured from the local LocalCart API (seeded demo data),
/// so model tests break if the app drifts from the real backend contract.
/// `flutter test` runs from the package root, so paths are relative to it.
Json loadFixture(String name) => jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Json;

/// The `data` object of a single-resource response.
Json fixtureData(String name) => loadFixture(name)['data'] as Json;
