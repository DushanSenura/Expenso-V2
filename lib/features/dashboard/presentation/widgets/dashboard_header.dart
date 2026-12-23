import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../app/router/route_names.dart';
import '../../../profile/data/profile_repository.dart';
import '../../../notifications/presentation/notification_screens.dart';
import '../../domain/dashboard_calculations.dart';

class DashboardHeader extends ConsumerWidget {
  const DashboardHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final profile = ref.watch(profileProvider).value;
    final now = DateTime.now();
    final avatar = profile?.avatarPath;
    ImageProvider? image;
    if (avatar != null && !kIsWeb && File(avatar).existsSync()) {
      image = FileImage(File(avatar));
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppDates.longWeekdayMonthDay().format(now),
                style: t.bodySmall,
              ),
              Text(
                '${greetingFor(now)}${profile == null ? '' : ', ${profile.name.split(' ').first}'}',
                style: t.headlineMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const NotificationBell(),
        IconButton(
          tooltip: 'Search transactions',
          icon: const Icon(Icons.search),
          onPressed: () => context.go(RouteNames.transactions),
        ),
        Semantics(
          button: true,
          label: 'Profile and settings',
          child: InkResponse(
            onTap: () => context.go(RouteNames.more),
            radius: 24,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: CircleAvatar(
                  backgroundImage: image,
                  child: image == null
                      ? Text(
                          (profile?.name.isNotEmpty ?? false)
                              ? profile!.name[0].toUpperCase()
                              : '?',
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
