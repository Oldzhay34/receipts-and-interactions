import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/widgets/glass/glass.dart';
import '../../domain/validators.dart';
import '../controllers/auth_form_controller.dart';
import 'auth_page_scaffold.dart';

class RegisterPage extends ConsumerWidget {
  const RegisterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(registerFormProvider);
    final controller = ref.read(registerFormProvider.notifier);
    return AuthPageScaffold(
      title: 'Create account',
      subtitle: 'Your ratings make the recommendations personal.',
      children: <Widget>[
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              GlassTextField(
                label: 'Name',
                icon: Icons.person_outline_rounded,
                textInputAction: TextInputAction.next,
                autofillHints: const <String>[AutofillHints.name],
                errorText: form.fieldErrors['displayName'],
                onChanged: controller.setDisplayName,
              ),
              const SizedBox(height: 12),
              GlassTextField(
                label: 'Email',
                icon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const <String>[AutofillHints.email],
                errorText: form.fieldErrors['email'],
                onChanged: controller.setEmail,
              ),
              const SizedBox(height: 12),
              GlassTextField(
                label: 'Password',
                hint: 'At least ${AuthValidators.passwordMin} characters',
                icon: Icons.lock_outline_rounded,
                obscureText: true,
                textInputAction: TextInputAction.done,
                autofillHints: const <String>[AutofillHints.newPassword],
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
          label: 'Create account',
          expand: true,
          loading: form.submitting,
          onPressed: controller.submit,
        ),
        const SizedBox(height: 8),
        GlassButton(
          label: 'I already have an account',
          variant: GlassButtonVariant.secondary,
          expand: true,
          onPressed: () => context.canPop()
              ? context.pop()
              : context.go(AppRoutes.login),
        ),
      ],
    );
  }
}
