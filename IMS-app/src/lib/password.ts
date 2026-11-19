/** The desktop app's password rules, so a weak password is caught before it is sent. */
export function passwordProblems(password: string, username: string): string[] {
  const problems: string[] = [];
  if (password.length < 12) problems.push('At least 12 characters.');
  if (!/[A-Z]/.test(password) || !/[a-z]/.test(password)) problems.push('Capital and small letters.');
  if (!/\d/.test(password)) problems.push('A number.');
  if (!/[^A-Za-z0-9\s]/.test(password)) problems.push('A symbol, such as ! # @ or -.');
  if (new Set(password.toLowerCase()).size <= 1 && password) problems.push('Not one character repeated.');
  if (username.length >= 3 && password.toLowerCase().includes(username.toLowerCase())) problems.push('Not your username.');
  return problems;
}
