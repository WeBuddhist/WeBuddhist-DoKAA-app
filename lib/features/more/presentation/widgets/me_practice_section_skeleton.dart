import 'package:flutter/material.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Placeholder for `MePracticeSection` while the stats load.
class MePracticeSectionSkeleton extends StatelessWidget {
  const MePracticeSectionSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Skeletonizer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(
              height: 44,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Bone.text(words: 2, fontSize: 20),
              ),
            ),
            MeCard(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Bone.text(words: 2, fontSize: 22),
                  const SizedBox(height: 8),
                  const Bone.text(words: 4, fontSize: 14),
                  // Where the month's name and weekdays will be.
                  const SizedBox(height: 82),
                  for (var week = 0; week < 5; week++)
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          for (var day = 0; day < 7; day++)
                            const Expanded(
                              child: Center(child: Bone.circle(size: 34)),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            MeRowsCard(
              rows: [
                for (var row = 0; row < 3; row++)
                  const SizedBox(
                    height: 52,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(child: Bone.text(words: 2, fontSize: 15)),
                          Bone.text(words: 1, fontSize: 15),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
