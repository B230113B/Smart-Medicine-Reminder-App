import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw; 
import 'package:printing/printing.dart';
import '../utils/navigation_helper.dart';
import 'user_home_page.dart';

class GenerateReportPage extends StatefulWidget {
  const GenerateReportPage({super.key});

  @override
  State<GenerateReportPage> createState() => _GenerateReportPageState();
}

class _GenerateReportPageState extends State<GenerateReportPage> {
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 7));
  DateTime _endDate = DateTime.now();
  
  String _selectedReportType = 'Overall Performance (Pie)'; 
  bool _isGenerating = false;

  final List<String> _reportTypes = [
    'Overall Performance (Pie)',
    'Status Distribution (Bar)',
    'Adherence Trend (Line)',
  ];

  Future<void> _selectDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF0061FF),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = picked;
          if (_endDate.isBefore(picked)) {
            _endDate = picked;
          }
        } else {
          _endDate = picked;
          if (_startDate.isAfter(picked)) {
            _startDate = picked;
          }
        }
      });
    }
  }

  Future<void> _generateAndShowPdf() async {
    setState(() => _isGenerating = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception("User not logged in");
      }

      final start = DateTime(_startDate.year, _startDate.month, _startDate.day);
      final end = DateTime(_endDate.year, _endDate.month, _endDate.day, 23, 59, 59);

      final snapshot = await FirebaseFirestore.instance
          .collection('users account')
          .doc(user.uid)
          .collection('history')
          .where('takenTime', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
          .where('takenTime', isLessThanOrEqualTo: Timestamp.fromDate(end))
          .get();

      int taken = 0;
      int skipped = 0;
      int missed = 0;
      
      Map<String, List<String>> dailyStats = {};

      int daysDifference = end.difference(start).inDays;
      for (int i = 0; i <= daysDifference; i++) {
        DateTime d = start.add(Duration(days: i));
        String dateKey = DateFormat('yyyy-MM-dd').format(d);
        dailyStats[dateKey] = [];
      }

      for (var doc in snapshot.docs) {
        final data = doc.data();
        final status = data['status'] as String?;
        final timestamp = data['takenTime'] as Timestamp?;
        
        if (status == 'Taken') {
          taken++;
        } else if (status == 'Skipped') {
          skipped++;
        } else if (status == 'Missed') {
          missed++;
        }

        if (timestamp != null && status != null) {
          String dateKey = DateFormat('yyyy-MM-dd').format(timestamp.toDate());
          if (dailyStats.containsKey(dateKey)) {
            dailyStats[dateKey]!.add(status);
          }
        }
      }
      
      int total = taken + skipped + missed;
      double adherenceRate = total == 0 ? 0.0 : (taken / total * 100);

      final pdf = pw.Document();

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Header(
                  level: 0,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Medication Report', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
                      pw.Text('Generated: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey)),
                    ],
                  ),
                ),
                pw.SizedBox(height: 20),

                pw.Text('Date Range: ${DateFormat('yyyy-MM-dd').format(_startDate)} to ${DateFormat('yyyy-MM-dd').format(_endDate)}'),
                pw.Text('Report Type: $_selectedReportType'),
                pw.SizedBox(height: 50),

                pw.Text('Summary Statistics', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 10),
                
                pw.TableHelper.fromTextArray(
                  headers: ['Category', 'Count', 'Percentage'],
                  data: [
                    ['Taken', taken.toString(), '${total == 0 ? 0 : (taken / total * 100).toStringAsFixed(1)}%'],
                    ['Missed', missed.toString(), '${total == 0 ? 0 : (missed / total * 100).toStringAsFixed(1)}%'], 
                    ['Skipped', skipped.toString(), '${total == 0 ? 0 : (skipped / total * 100).toStringAsFixed(1)}%'], 
                    ['Total', total.toString(), '100%'],
                  ],
                  border: pw.TableBorder.all(),
                  headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
                  cellAlignments: {
                    0: pw.Alignment.centerLeft,
                    1: pw.Alignment.center,
                    2: pw.Alignment.centerRight,
                  },
                ),
                pw.SizedBox(height: 20),
                
                pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.blue50,
                    border: pw.Border.all(color: PdfColors.blue),
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Adherence Rate', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                      pw.Text('${adherenceRate.toStringAsFixed(1)}%', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.blue)),
                    ],
                  ),
                ),

                pw.SizedBox(height: 70),

                _buildPdfChart(taken, skipped, missed, dailyStats, _selectedReportType),
                
                pw.Spacer(),
                pw.Divider(),
                pw.Text('This report is generated automatically by Smart Medicine Reminder.', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey)),
              ],
            );
          },
        ),
      );

      if (mounted) {
        await Printing.layoutPdf(
          onLayout: (PdfPageFormat format) async => pdf.save(),
        );
      }

    } catch (e) {
      debugPrint("Error generating PDF: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
      }
    } finally {
      if (mounted) {
        setState(() => _isGenerating = false);
      }
    }
  }

  pw.Widget _buildPdfChart(int taken, int skipped, int missed, Map<String, List<String>> dailyStats, String type) {
    if (type.contains('Pie')) {
      return _buildPieChart(taken, skipped, missed);
    } else if (type.contains('Bar')) {
      return _buildBarChart(taken, skipped, missed);
    } else {
      return _buildLineChart(dailyStats);
    }
  }

  // Pie Chart
  pw.Widget _buildPieChart(int taken, int skipped, int missed) {
    final total = taken + skipped + missed;
    final title = pw.Center(child: pw.Text('Overall Performance', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.grey)));
    
    if (total == 0) {
      return pw.Column(children: [title, pw.SizedBox(height: 20), pw.Text("No data available")]);
    }

    final double takenAngle = (taken / total) * 360;
    final double missedAngle = (missed / total) * 360;
    final double skippedAngle = (skipped / total) * 360;

    String buildArcPath(double startAngle, double sweep) {
      final startRad = (startAngle - 90) * (math.pi / 180);
      final endRad = (startAngle + sweep - 90) * (math.pi / 180);
      final cx = 100.0; final cy = 100.0; final r = 90.0;
      
      final x1 = cx + r * math.cos(startRad);
      final y1 = cy + r * math.sin(startRad);
      final x2 = cx + r * math.cos(endRad);
      final y2 = cy + r * math.sin(endRad);
      
      final largeArc = sweep > 180 ? 1 : 0;
      
      if (sweep >= 360) {
        return '<circle cx="$cx" cy="$cy" r="$r" />';
      }
      return '<path d="M $cx $cy L $x1 $y1 A $r $r 0 $largeArc 1 $x2 $y2 Z" />';
    }

    String svgContent = '<svg width="200" height="200">';
    double currentAngle = 0;

    if (taken > 0) {
      svgContent += buildArcPath(currentAngle, takenAngle).replaceAll('/>', ' fill="#4CAF50" />');
      currentAngle += takenAngle;
    }
    if (missed > 0) {
      svgContent += buildArcPath(currentAngle, missedAngle).replaceAll('/>', ' fill="#F44336" />');
      currentAngle += missedAngle;
    }
    if (skipped > 0) {
      svgContent += buildArcPath(currentAngle, skippedAngle).replaceAll('/>', ' fill="#FF9800" />');
      currentAngle += skippedAngle;
    }
    svgContent += '</svg>';

    return pw.Column(
      children: [
        title,
        pw.SizedBox(height: 20),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.SvgImage(svg: svgContent),
            pw.SizedBox(width: 30),
            // Legend
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildLegendItem(PdfColors.green, "Taken (${(taken/total*100).toStringAsFixed(1)}%)"),
                pw.SizedBox(height: 5),
                _buildLegendItem(PdfColors.red, "Missed (${(missed/total*100).toStringAsFixed(1)}%)"),
                pw.SizedBox(height: 5),
                _buildLegendItem(PdfColors.orange, "Skipped (${(skipped/total*100).toStringAsFixed(1)}%)"),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // Bar Chart
  pw.Widget _buildBarChart(int taken, int skipped, int missed) {
    int maxRaw = [taken, skipped, missed].reduce((curr, next) => curr > next ? curr : next);
    
    int maxY = ((maxRaw + 4) ~/ 5) * 5; 
    
    if (maxY - maxRaw < 5) {
      maxY += 5;
    }
    
    if (maxY < 5) maxY = 5;

    const double chartHeight = 150.0;
    
    List<pw.Widget> yLabels = [];
    for (int i = 5; i >= 0; i--) {
      yLabels.add(pw.Text((maxY * i / 5).toStringAsFixed(0), style: const pw.TextStyle(fontSize: 9)));
    }

    final title = pw.Center(child: pw.Text('Status Distribution', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.grey)));

    return pw.Column(
      children: [
        title,
        pw.SizedBox(height: 15),
        pw.Transform.translate(
          offset: const PdfPoint(-40, 0),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              // Y-Axis Title
              pw.Transform.translate(
                offset: const PdfPoint(23, 14), 
                child: pw.Container(
                  height: chartHeight,
                  alignment: pw.Alignment.center,
                  child: pw.Transform.rotate(
                    angle: -math.pi / 2,
                    child: pw.Text('Number of Occurrences', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey)),
                  ),
                ),
              ),
              
              // Y-Axis Labels
              pw.Transform.translate(
                offset: const PdfPoint(0, 20), 
                child: pw.Container(
                  height: chartHeight,
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: yLabels,
                  ),
                ),
              ),
              pw.SizedBox(width: 5),

              // Chart Area + X Labels
              pw.Expanded(
                child: pw.Column(
                  children: [
                    pw.Container(
                      height: chartHeight,
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(
                          left: pw.BorderSide(color: PdfColors.black, width: 1),
                          bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                        ),
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          _buildFixedBarOnly(taken, maxY, chartHeight, PdfColors.green), 
                          _buildFixedBarOnly(missed, maxY, chartHeight, PdfColors.red),   
                          _buildFixedBarOnly(skipped, maxY, chartHeight, PdfColors.orange), 
                        ],
                      ),
                    ),
                    // X-Axis Labels
                    pw.SizedBox(height: 4),
                    pw.Row(
                      children: [
                        pw.Expanded(child: pw.Center(child: pw.Text('Taken', style: const pw.TextStyle(fontSize: 9)))),
                        pw.Expanded(child: pw.Center(child: pw.Text('Missed', style: const pw.TextStyle(fontSize: 9)))),
                        pw.Expanded(child: pw.Center(child: pw.Text('Skipped', style: const pw.TextStyle(fontSize: 9)))),
                      ],
                    ),
                    pw.SizedBox(height: 10),
                    pw.Text("Medication Status", style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _buildFixedBarOnly(int value, int maxY, double chartHeight, PdfColor color) {
    final double barHeight = (value / maxY) * chartHeight;
    return pw.Expanded(
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.end,
        children: [
          if (value > 0)
            pw.Text(value.toString(), style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 2),
          pw.Container(
            width: 30,
            height: barHeight,
            color: color,
          ),
        ],
      ),
    );
  }

  // Line Chart
  pw.Widget _buildLineChart(Map<String, List<String>> dailyStats) {
    final title = pw.Center(child: pw.Text('Adherence Trend', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.grey)));

    if (dailyStats.isEmpty) {
      return pw.Column(children: [title, pw.SizedBox(height: 20), pw.Text("No data available")]);
    }

    List<double> values = [];
    List<String> dates = dailyStats.keys.toList()..sort();

    for (var date in dates) {
      final statuses = dailyStats[date]!;
      int taken = statuses.where((s) => s == 'Taken').length;
      int total = statuses.length;
      values.add(total == 0 ? 0.0 : (taken / total * 100));
    }

    const double chartHeight = 150.0;
    const double chartWidth = 350.0;

    return pw.Column(
      children: [
        title,
        pw.SizedBox(height: 15),
        pw.Transform.translate(
          offset: const PdfPoint(-40, 0),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              // Y-Axis Title 
              pw.Transform.translate(
                offset: const PdfPoint(15, 0), 
                child: pw.Container(
                  height: chartHeight,
                  alignment: pw.Alignment.center,
                  child: pw.Transform.rotate(
                    angle: -math.pi / 2,
                    child: pw.Text('Adherence Rate (%)', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey)),
                  ),
                ),
              ),
              
              // Y-Axis Labels 
              pw.Transform.translate(
                offset: const PdfPoint(0, 8), 
                child: pw.Container(
                  height: chartHeight,
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('100%', style: const pw.TextStyle(fontSize: 9)),
                      pw.Text('75%', style: const pw.TextStyle(fontSize: 9)),
                      pw.Text('50%', style: const pw.TextStyle(fontSize: 9)),
                      pw.Text('25%', style: const pw.TextStyle(fontSize: 9)),
                      pw.Text('0%', style: const pw.TextStyle(fontSize: 9)),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 5),
              
              // Chart Content
              pw.Column(
                children: [
                  pw.Container(
                    height: chartHeight,
                    width: chartWidth,
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        left: pw.BorderSide(color: PdfColors.black, width: 1),
                        bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                      ),
                    ),
                    child: pw.CustomPaint(
                      size: const PdfPoint(chartWidth, chartHeight),
                      painter: (canvas, size) {
                        if (values.length < 2) return;
                        final double xStep = size.x / (values.length - 1);
                        final double yRatio = size.y / 100.0;

                        canvas.setStrokeColor(PdfColors.blue);
                        canvas.setLineWidth(2);
                        for (int i = 0; i < values.length - 1; i++) {
                          canvas.drawLine(i * xStep, values[i] * yRatio, (i + 1) * xStep, values[i+1] * yRatio);
                        }
                        
                        canvas.setFillColor(PdfColors.blue);
                        for (int i = 0; i < values.length; i++) {
                          canvas.drawEllipse(i * xStep, values[i] * yRatio, 2, 2);
                        }
                        canvas.strokePath();
                      },
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  
                  // X-Axis Labels
                  pw.Container(
                    width: chartWidth,
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: List.generate(dates.length, (index) {
                        if (dates.length > 10 && index % 2 != 0) {
                          return pw.SizedBox(width: 1);
                        }
                        DateTime d = DateTime.parse(dates[index]);
                        return pw.Text(
                          DateFormat('MM/dd').format(d), 
                          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey)
                        );
                      }),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _buildLegendItem(PdfColor color, String text) {
    return pw.Row(
      children: [
        pw.Container(width: 10, height: 10, color: color),
        pw.SizedBox(width: 5),
        pw.Text(text, style: const pw.TextStyle(fontSize: 10)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFEAF4FF), Color(0xFFE8FFF4)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        navigateWithLoading(context, const UserHomePage());
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFFBFD9FF)),
                          borderRadius: BorderRadius.circular(14),
                          color: Colors.white,
                        ),
                        child: const Icon(Icons.arrow_back, color: Color(0xFF0061FF)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'Generate Report',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Color(0xFF003366)),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text("Step 1: Select Date Range", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                            const SizedBox(height: 15),
                            Row(
                              children: [
                                Expanded(child: _buildDateButton("Start Date", _startDate, true)),
                                const SizedBox(width: 12),
                                Expanded(child: _buildDateButton("End Date", _endDate, false)),
                              ],
                            ),
                          ],
                        ),
                      ),
                      
                      const SizedBox(height: 20),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text("Step 2: Choose Report Type", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                            const SizedBox(height: 15),
                            ..._reportTypes.map((type) {
                              final isSelected = _selectedReportType == type;
                              return GestureDetector(
                                onTap: () => setState(() => _selectedReportType = type),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                                  decoration: BoxDecoration(
                                    color: isSelected ? const Color(0xFF0061FF).withValues(alpha: 0.05) : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: isSelected ? const Color(0xFF0061FF) : Colors.transparent),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                                        color: isSelected ? const Color(0xFF0061FF) : Colors.grey,
                                      ),
                                      const SizedBox(width: 12),
                                      Text(type, style: TextStyle(fontSize: 14, fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal, color: const Color(0xFF003366))),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, -4))],
                ),
                child: Container(
                  width: double.infinity,
                  height: 55,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0061FF), Color(0xFF00C16A)], 
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: ElevatedButton(
                    onPressed: _isGenerating ? null : _generateAndShowPdf,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    child: _isGenerating 
                      ? const SizedBox(height: 24, width: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text("Generate Report", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateButton(String label, DateTime date, bool isStart) {
    return GestureDetector(
      onTap: () => _selectDate(isStart),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(DateFormat('MM/dd/yyyy').format(date), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF003366))),
                const Icon(Icons.calendar_today_rounded, size: 16, color: Color(0xFF0061FF)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}