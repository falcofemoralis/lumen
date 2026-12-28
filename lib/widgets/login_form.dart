import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/session.dart';
import '../theme.dart';
import 'phone_sheet.dart';
import 'press_ripple.dart';
import 'tv_button.dart';
import 'tv_dialog.dart';
import 'tv_text_field.dart';

/// "You are not logged in" with a button opening the sign-in dialog (RN LoginForm), shown by the screens that need an account.
class LoginForm extends StatelessWidget {
  const LoginForm({super.key, this.autofocus = false});

  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          InfoBlock(title: t('You are not logged in'), subtitle: t('Sign in to sync content')),
          TvButton(
            label: t('Log In'),
            // Not from the drawer: the page may be built while the user is still in it.
            autofocus: autofocus && FocusManager.instance.primaryFocus is FocusScopeNode?,
            onPressed: () => showLoginDialog(context),
          ),
        ],
      ),
    );
  }
}

/// A title with a dimmer line below it and an icon above (RN InfoBlock), for empty and
/// signed-out states.
class InfoBlock extends StatelessWidget {
  const InfoBlock({super.key, required this.title, this.subtitle, this.icon = LucideIcons.info});

  final String title;
  final String? subtitle;

  /// Null for none: a heading rather than a state.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (icon != null)
          Container(
            width: 42,
            height: 42,
            margin: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(
              // Seen on a dialog too, which has the color of the RN circle.
              color: AppColors.surfaceHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: AppColors.text),
          ),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
      ],
    );
  }
}

/// The sign-in dialog, on a phone a panel at the bottom. True once signed in.
///
/// Signs in the main account, unless [onLogin] is given (the second account in
/// Settings); [title] replaces the default heading.
Future<bool> showLoginDialog(
  BuildContext context, {
  String? title,
  Future<void> Function(String name, String password)? onLogin,
}) async {
  if (!ProviderScope.containerOf(context, listen: false).read(isTvProvider)) {
    return await showPhoneForm<bool>(
          context,
          builder: (context) => _LoginDialog(title: title, onLogin: onLogin),
        ) ??
        false;
  }
  final bool? result = await showTvDialog<bool>(
    context,
    label: title ?? t('Log In'),
    maxWidth: 480,
    builder: (context) => _LoginDialog(title: title, onLogin: onLogin),
  );
  return result ?? false;
}

class _LoginDialog extends ConsumerStatefulWidget {
  const _LoginDialog({this.title, this.onLogin});

  final String? title;
  final Future<void> Function(String name, String password)? onLogin;

  @override
  ConsumerState<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends ConsumerState<_LoginDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final GlobalKey<TvTextFieldState> _passwordKey = GlobalKey();
  final FocusNode _submitNode = FocusNode(debugLabel: 'login:submit');
  bool _loading = false;
  bool _passwordHidden = true;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _submitNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final String name = _name.text.trim();
      final String password = _password.text.trim();
      if (widget.onLogin case final onLogin?) {
        await onLogin(name, password);
      } else {
        await ref.read(sessionProvider.notifier).login(name, password);
      }
      Messages.show(t('Successfully logged in!'));
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      Messages.error(error);
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(isTvProvider)) return _buildPhone();
    // Scrolls when the keyboard leaves too little room; the field being edited is kept in
    // view by the text field itself.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              InfoBlock(
                title: widget.title ?? t('Log In'),
                subtitle: t('Enter your credentials to continue'),
                icon: null,
              ),
              TvTextField(
                controller: _name,
                placeholder: t('Login or email'),
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                // Straight on to the password, keyboard and all.
                onSubmitted: (_) => _passwordKey.currentState?.startEditing(),
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: TvTextField(
                      controller: _password,
                      key: _passwordKey,
                      placeholder: t('Password'),
                      obscureText: _passwordHidden,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submitNode.requestFocus(),
                    ),
                  ),
                  TvRoundButton(
                    icon: _passwordHidden ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 48,
                    onPressed: () => setState(() => _passwordHidden = !_passwordHidden),
                  ),
                ],
              ),
              SizedBox(
                width: double.infinity,
                child: Center(
                  child: TvButton(
                    label: t('Sign in'),
                    focusNode: _submitNode,
                    onPressed: _submit,
                  ),
                ),
              ),
            ],
          ),
          if (_loading) _Busy(color: AppColors.backgroundLight),
        ],
      ),
    );
  }

  Widget _buildPhone() {
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20) +
              EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.title ?? t('Log In'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  t('Enter your credentials to continue'),
                  style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                _PhoneField(
                  controller: _name,
                  placeholder: t('Login or email'),
                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                _PhoneField(
                  controller: _password,
                  placeholder: t('Password'),
                  autofillHints: const [AutofillHints.password],
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                PressRipple(
                  onTap: _submit,
                  color: AppColors.primary,
                  borderRadius: const BorderRadius.all(Radius.circular(22)),
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      child: Text(
                        t('Sign in'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textOnContrast,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_loading) _Busy(color: AppColors.backgroundLight),
      ],
    );
  }
}

/// Covers the form while signing in.
class _Busy extends StatelessWidget {
  const _Busy({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ColoredBox(
          color: color.withAlpha(0x99),
          child: Center(
            child: SizedBox.square(
              dimension: 32,
              child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
            ),
          ),
        ),
      );
}

class _PhoneField extends StatefulWidget {
  const _PhoneField({
    required this.controller,
    required this.placeholder,
    required this.autofillHints,
    required this.textInputAction,
    this.keyboardType,
    this.onSubmitted,
    this.obscureText = false,
  });

  final TextEditingController controller;
  final String placeholder;
  final List<String> autofillHints;
  final TextInputAction textInputAction;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onSubmitted;

  /// A password: hidden, with an eye to show it.
  final bool obscureText;

  @override
  State<_PhoneField> createState() => _PhoneFieldState();
}

class _PhoneFieldState extends State<_PhoneField> {
  late bool _hidden = widget.obscureText;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      autofillHints: widget.autofillHints,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      obscureText: _hidden,
      autocorrect: false,
      enableSuggestions: !widget.obscureText,
      style: TextStyle(fontSize: 15, color: AppColors.text),
      cursorColor: AppColors.secondary,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: AppColors.surfaceHigh,
        hintText: widget.placeholder,
        hintStyle: TextStyle(fontSize: 15, color: AppColors.textSecondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(22)),
          borderSide: BorderSide.none,
        ),
        suffixIcon: !widget.obscureText
            ? null
            : IconButton(
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(
                  _hidden ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ),
      ),
    );
  }
}
