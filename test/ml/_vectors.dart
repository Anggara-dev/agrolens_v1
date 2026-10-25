// Test vector dihasilkan oleh colab/test_reference.py (implementasi referensi Python yang sudah diuji).
import 'dart:convert';
import 'dart:io';

Map<String, dynamic> loadVectors() =>
    jsonDecode(File('test/vectors/flutter_vectors.json').readAsStringSync()) as Map<String, dynamic>;

List<double> doubles(dynamic list) => (list as List).map((e) => (e as num).toDouble()).toList();
List<int> ints(dynamic list) => (list as List).map((e) => (e as num).toInt()).toList();
