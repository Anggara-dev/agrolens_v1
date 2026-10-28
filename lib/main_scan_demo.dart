// Aplikasi demo untuk menguji integrasi model TANPA mengubah UI AgroLens yang sudah ada.
// Jalankan:  flutter run -t lib/main_scan_demo.dart
import 'package:flutter/material.dart';

import 'features/scan_live/model_self_test_page.dart';
import 'features/scan_live/runtime_benchmark_page.dart';
import 'features/scan_live/scan_history_page.dart';
import 'features/scan_live/live_scan_page.dart';
import 'features/scan_live/scan_repository.dart';
import 'ml/sensor_reading.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AgroLensScanDemo());
}

class AgroLensScanDemo extends StatelessWidget {
  const AgroLensScanDemo({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AgroLens · Demo Scan',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2E7D32), useMaterial3: true),
      home: const _DemoHome(),
    );
  }
}

class _DemoHome extends StatefulWidget {
  const _DemoHome();

  @override
  State<_DemoHome> createState() => _DemoHomeState();
}

class _DemoHomeState extends State<_DemoHome> {
  final _repo = InMemoryScanRepository();
  bool _simulasiSensor = false;

  SensorSource get _sensors => _simulasiSensor
      ? FixedSensorSource(SensorReading(
          temperatureC: 29.5,
          soilPh: 6.1,
          soilMoisturePct: 72,
          timestamp: DateTime.now(),
        ))
      : const NoSensorSource();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF7F0),
      appBar: AppBar(title: const Text('AgroLens · Demo Scan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.fact_check),
            label: const Text('1. Uji Model (golden) — jalankan pertama kali'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ModelSelfTestPage())),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.center_focus_strong),
            label: const Text('2. Mulai Scan (kamera)'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => LiveScanPage(repository: _repo, sensors: _sensors)),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.speed),
            label: const Text('3. Benchmark runtime (±2–4 menit)'),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => const RuntimeBenchmarkPage())),
          ),
          SwitchListTile(
            title: const Text('Simulasikan data sensor IoT'),
            subtitle: const Text('Suhu 29,5 °C · pH 6,1 · kelembapan 72% (hanya untuk uji)'),
            value: _simulasiSensor,
            onChanged: (v) => setState(() => _simulasiSensor = v),
          ),
          const Divider(),
          ListenableBuilder(
            listenable: _repo,
            builder: (context, _) => FutureBuilder<List<ScanRecord>>(
              future: _repo.all(),
              builder: (context, snap) => ListTile(
                leading: const Icon(Icons.history),
                title: const Text('Riwayat (tersimpan otomatis)'),
                subtitle: Text('${snap.data?.length ?? 0} pemeriksaan · disimpan di memori, hilang saat aplikasi ditutup'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => ScanHistoryPage(repository: _repo))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
