import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/typography.dart';

class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.title,
    required this.message,
    this.involvedIds = const [],
    this.secondaryLabel,
    this.secondaryIds = const [],
  });

  final String title;
  final String message;
  final List<String> involvedIds;
  final String? secondaryLabel;
  final List<String> secondaryIds;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final warningColor = tokens.warning;
    final errorColor = tokens.error;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md + 2),
      decoration: BoxDecoration(
        color: errorColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.field),
        border: Border.all(color: errorColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: errorColor, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: tokens.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: TextStyle(color: tokens.ink, fontSize: 13, height: 1.45),
          ),
          if (involvedIds.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final id in involvedIds)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: errorColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        id,
                        style: engineeringTextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: errorColor,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (secondaryIds.isNotEmpty) ...[
            const SizedBox(height: 10),
            if (secondaryLabel != null) ...[
              Text(
                secondaryLabel!,
                style: TextStyle(
                  color: tokens.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final id in secondaryIds)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.warningContainer,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: warningColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        id,
                        style: engineeringTextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: warningColor,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
