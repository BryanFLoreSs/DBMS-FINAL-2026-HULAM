import React, { useState } from 'react';
import { validateEmail, validatePasswordReset, validateResetCode } from '../lib/admin_helpers.js';
import { StatusAlert } from '../components/SharedUi.jsx';

function validateField(name, value) {
  if (name === 'email') return validateEmail(value);
  if (name === 'password' && !value) return 'Enter your password.';
  return '';
}

function PasswordInput({ label, name, autoComplete, value, onChange, onBlur, error, errorId, disabled }) {
  const [visible, setVisible] = useState(false);
  return (
    <label className="form-field">{label}
      <span className="password-field">
        <input
          name={name}
          type={visible ? 'text' : 'password'}
          autoComplete={autoComplete}
          value={value}
          onChange={onChange}
          onBlur={onBlur}
          aria-invalid={Boolean(error) || undefined}
          aria-describedby={error ? errorId : undefined}
          disabled={disabled}
        />
        <button
          type="button"
          className="quiet compact password-toggle"
          aria-label={visible ? `Hide ${label.toLowerCase()}` : `Show ${label.toLowerCase()}`}
          aria-pressed={visible}
          disabled={disabled}
          onClick={() => setVisible(current => !current)}
        >
          {visible ? 'Hide' : 'Show'}
        </button>
      </span>
      <span className="field-error-slot" id={errorId} role={error ? 'alert' : undefined}>
        {error ? <span className="field-error">{error}</span> : null}
      </span>
    </label>
  );
}

export function LoginForm({ client, onForgot }) {
  const [values, setValues] = useState({ email: '', password: '' });
  const [errors, setErrors] = useState({});
  const [touched, setTouched] = useState({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  function change(event) {
    const { name, value } = event.target;
    setValues(current => ({ ...current, [name]: value }));
    if (touched[name]) setErrors(current => ({ ...current, [name]: validateField(name, value) }));
  }

  function blur(event) {
    const { name, value } = event.target;
    setTouched(current => ({ ...current, [name]: true }));
    setErrors(current => ({ ...current, [name]: validateField(name, value) }));
  }

  async function submit(event) {
    event.preventDefault();
    const found = { email: validateField('email', values.email), password: validateField('password', values.password) };
    setErrors(found);
    setTouched({ email: true, password: true });
    const firstInvalid = Object.keys(found).find(name => found[name]);
    if (firstInvalid) {
      event.currentTarget.elements[firstInvalid].focus();
      return;
    }
    setError('');
    setBusy(true);
    try {
      const result = await client.auth.signInWithPassword({ email: values.email.trim(), password: values.password });
      if (result.error) throw result.error;
    } catch (problem) {
      setBusy(false);
      setError(
        problem?.code === 'invalid_credentials'
          ? 'The email or password is incorrect.'
          : problem?.code === 'email_not_confirmed'
            ? 'Confirm your email before signing in.'
            : 'Could not sign in. Check your connection and try again.',
      );
    }
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <label className="form-field">Email
        <input
          name="email"
          type="email"
          autoComplete="username"
          value={values.email}
          onChange={change}
          onBlur={blur}
          aria-invalid={Boolean(errors.email) || undefined}
          aria-describedby={errors.email ? 'email-error' : undefined}
          disabled={busy}
        />
        <span className="field-error-slot" id="email-error" role={errors.email ? 'alert' : undefined}>
          {errors.email ? <span className="field-error">{errors.email}</span> : null}
        </span>
      </label>
      <PasswordInput
        label="Password"
        name="password"
        autoComplete="current-password"
        value={values.password}
        onChange={change}
        onBlur={blur}
        error={errors.password}
        errorId="password-error"
        disabled={busy}
      />
      <button className="primary" disabled={busy}>
        {busy && <span className="spinner" aria-hidden="true" />}
        {busy ? 'Signing in…' : 'Sign in'}
      </button>
      <button type="button" className="link" onClick={onForgot} disabled={busy}>Forgot password?</button>
      {error && (
        <div className="toast-stack" aria-live="assertive">
          <StatusAlert kind="error" onDismiss={() => setError('')}>{error}</StatusAlert>
        </div>
      )}
    </form>
  );
}

export function ResetRequestForm({ busy, onSendCode, onVerifyCode, onBack, messages }) {
  const [stage, setStage] = useState('email');
  const [email, setEmail] = useState('');
  const [emailError, setEmailError] = useState('');
  const [code, setCode] = useState('');
  const [codeError, setCodeError] = useState('');

  async function submitEmail(event) {
    event.preventDefault();
    const err = validateEmail(email);
    setEmailError(err);
    if (err) {
      event.currentTarget.elements.email.focus();
      return;
    }
    const ok = await onSendCode(email.trim());
    if (ok) {
      setStage('code');
      setCode('');
      setCodeError('');
    }
  }

  async function submitCode(event) {
    event.preventDefault();
    const err = validateResetCode(code);
    setCodeError(err);
    if (err) {
      event.currentTarget.elements.code.focus();
      return;
    }
    await onVerifyCode(email.trim(), code.trim());
  }

  if (stage === 'code') {
    return (
      <form className="card" onSubmit={submitCode} noValidate>
        <p className="hint" style={{ marginTop: 0 }}>
          Enter the verification code sent to <strong>{email.trim()}</strong>.
        </p>
        <label className="form-field">Verification code
          <input
            name="code"
            type="text"
            inputMode="numeric"
            autoComplete="one-time-code"
            placeholder="e.g. 123456"
            value={code}
            onChange={event => {
              const next = event.target.value;
              setCode(next);
              if (codeError) setCodeError(validateResetCode(next));
            }}
            aria-invalid={Boolean(codeError) || undefined}
            aria-describedby={codeError ? 'reset-code-error' : undefined}
            disabled={busy}
            autoFocus
          />
          <span className="field-error-slot" id="reset-code-error" role={codeError ? 'alert' : undefined}>
            {codeError ? <span className="field-error">{codeError}</span> : null}
          </span>
        </label>
        <button className="primary" disabled={busy}>
          {busy && <span className="spinner" aria-hidden="true" />}
          {busy ? 'Verifying…' : 'Verify code'}
        </button>
        {messages}
        <div className="row" style={{ marginTop: 4 }}>
          <button type="button" className="link" disabled={busy} onClick={() => onSendCode(email.trim())}>
            Resend code
          </button>
          <button
            type="button"
            className="link"
            disabled={busy}
            onClick={() => { setStage('email'); setCode(''); setCodeError(''); }}
          >
            Change email
          </button>
        </div>
        <button type="button" className="link" onClick={onBack} disabled={busy}>Back to sign in</button>
      </form>
    );
  }

  return (
    <form className="card" onSubmit={submitEmail} noValidate>
      <p className="hint" style={{ marginTop: 0 }}>
        We&apos;ll send a verification code to your email. Once verified, you can set a new password.
      </p>
      <label className="form-field">Email
        <input
          name="email"
          type="email"
          autoComplete="username"
          value={email}
          onChange={event => {
            setEmail(event.target.value);
            if (emailError) setEmailError(validateEmail(event.target.value));
          }}
          aria-invalid={Boolean(emailError) || undefined}
          aria-describedby={emailError ? 'reset-email-error' : undefined}
          disabled={busy}
        />
        <span className="field-error-slot" id="reset-email-error" role={emailError ? 'alert' : undefined}>
          {emailError ? <span className="field-error">{emailError}</span> : null}
        </span>
      </label>
      <button className="primary" disabled={busy}>
        {busy && <span className="spinner" aria-hidden="true" />}
        {busy ? 'Sending…' : 'Send reset code'}
      </button>
      {messages}
      <div className="row" style={{ marginTop: 4 }}>
        <button type="button" className="link" onClick={onBack} disabled={busy}>Back to sign in</button>
        <button
          type="button"
          className="link"
          disabled={busy}
          onClick={() => {
            const err = validateEmail(email);
            setEmailError(err);
            if (!err) { setStage('code'); setCodeError(''); }
          }}
        >
          Already have a code?
        </button>
      </div>
    </form>
  );
}

export function UpdatePasswordForm({ busy, onSubmit, messages }) {
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [errors, setErrors] = useState({ password: '', confirm: '' });

  function submit(event) {
    event.preventDefault();
    const found = validatePasswordReset(password, confirm);
    setErrors(found);
    if (found.password) {
      event.currentTarget.elements.password.focus();
      return;
    }
    if (found.confirm) {
      event.currentTarget.elements.confirm.focus();
      return;
    }
    onSubmit(password);
  }

  return (
    <form className="card" onSubmit={submit} noValidate>
      <PasswordInput
        label="New password"
        name="password"
        autoComplete="new-password"
        value={password}
        onChange={event => {
          const next = event.target.value;
          setPassword(next);
          if (errors.password || errors.confirm) {
            setErrors(validatePasswordReset(next, confirm));
          }
        }}
        error={errors.password}
        errorId="new-password-error"
        disabled={busy}
      />
      <PasswordInput
        label="Confirm password"
        name="confirm"
        autoComplete="new-password"
        value={confirm}
        onChange={event => {
          const next = event.target.value;
          setConfirm(next);
          if (errors.confirm) {
            setErrors(validatePasswordReset(password, next));
          }
        }}
        error={errors.confirm}
        errorId="confirm-password-error"
        disabled={busy}
      />
      <button className="primary" disabled={busy}>
        {busy && <span className="spinner" aria-hidden="true" />}
        {busy ? 'Updating…' : 'Update password'}
      </button>
      {messages}
    </form>
  );
}
