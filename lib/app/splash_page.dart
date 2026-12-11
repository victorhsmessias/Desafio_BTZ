import 'package:material_ui/material_ui.dart';

import 'theme/app_spacing.dart';
import 'widgets/brand_header.dart';

/// Abertura enquanto a sessão guardada é lida.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.screenLogin),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Center(child: IntrinsicWidth(child: BrandHeader())),
              SizedBox(height: AppSpacing.xxl),
              CircularProgressIndicator(semanticsLabel: 'Carregando'),
            ],
          ),
        ),
      ),
    );
  }
}
