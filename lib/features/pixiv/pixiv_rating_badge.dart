import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/models/pixiv_artwork.dart';

class PixivRatingBadge extends StatelessWidget {
  const PixivRatingBadge(this.rating, {super.key});

  final PixivContentLevel rating;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: rating == PixivContentLevel.r18g
              ? AppColors.lightError
              : AppColors.pixivLight.primary,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(
            rating.label,
            semanticsLabel: '作品分级 ${rating.label}',
            style: AppTypography.micro.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
}
