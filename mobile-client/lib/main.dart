import 'package:flutter/material.dart';

import 'screens/app_shell.dart';
import 'state/tv_app_controller.dart';

void main() {
  runApp(const CleanerTvApp());
}

class CleanerTvApp extends StatelessWidget {
  const CleanerTvApp({super.key, this.controller});

  final TvAppController? controller;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFFD312E),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFFD312E),
      onPrimary: Colors.white,
      secondary: const Color(0xFFA50034),
      onSecondary: Colors.white,
      surface: const Color(0xFF1D1D1C),
      onSurface: const Color(0xFFF0ECE4),
      error: const Color(0xFFFF5A57),
      onError: Colors.white,
    );

    return MaterialApp(
      title: 'Очистка ТВ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: false,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF141414),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF141414),
          foregroundColor: Color(0xFFF0ECE4),
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0D0D0D),
          labelStyle: const TextStyle(color: Color(0xFF9A9791), fontSize: 13),
          hintStyle: const TextStyle(color: Color(0xFF6E6B66), fontSize: 13),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF3B3B39)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF3B3B39)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFFD312E), width: 1.5),
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFFD312E),
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFF333331),
            disabledForegroundColor: const Color(0xFF8A8781),
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            textStyle:
                const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFF0ECE4),
            side: const BorderSide(color: Color(0xFF4A4A47)),
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            textStyle:
                const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFFD312E),
            textStyle:
                const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Color(0xFFF0ECE4)),
          bodySmall: TextStyle(color: Color(0xFF9A9791)),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        dialogTheme: DialogTheme(
          backgroundColor: const Color(0xFF1D1D1C),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        dividerColor: const Color(0xFF2E2E2C),
      ),
      home: AppShell(controller: controller),
    );
  }
}
