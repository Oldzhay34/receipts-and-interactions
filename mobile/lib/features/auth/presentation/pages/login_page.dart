import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/widgets/glass/glass.dart';
import '../controllers/auth_form_controller.dart';
import '../widgets/password_field.dart';
import 'auth_page_scaffold.dart';

class LoginPage extends ConsumerWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(loginFormProvider);
    final controller = ref.read(loginFormProvider.notifier);
    return AuthPageScaffold(
      title: 'Welcome back',
      subtitle: 'Sign in to get recipes for what is in your kitchen.',
      children: <Widget>[
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              GlassTextField(
                label: 'Email',
                icon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const <String>[
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                autocorrect: false,
                enableSuggestions: false,
                enabled: !form.submitting,
                errorText: form.fieldErrors['email'],
                onChanged: controller.setEmail,
              ),
              const SizedBox(height: 12),
              PasswordField(
                enabled: !form.submitting,
                errorText: form.fieldErrors['password'],
                onChanged: controller.setPassword,
                onSubmitted: (_) => controller.submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (form.failure != null) AuthFailureBanner(form.failure!),
        GlassButton(
          label: 'Sign in',
          expand: true,
          loading: form.submitting,
          onPressed: controller.submit,
        ),
        const SizedBox(height: 8),
        GlassButton(
          label: 'Create an account',
          variant: GlassButtonVariant.secondary,
          expand: true,
          onPressed:
              form.submitting ? null : () => context.push(AppRoutes.register),
        ),
      ],
    );
  }
}
