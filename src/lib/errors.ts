/** Fout met een Nederlandse melding die direct aan de gebruiker getoond kan worden. */
export class AppError extends Error {}

export const CONNECTION_MESSAGE = 'Kan geen verbinding maken met de database.'

interface ErrorLike {
  message?: string
  code?: string
  status?: number
  name?: string
}

/** Vertaalt een Supabase-, netwerk- of andere fout naar een AppError. */
export function toAppError(error: unknown, httpStatus?: number): AppError {
  if (error instanceof AppError) return error

  const e: ErrorLike = typeof error === 'object' && error !== null ? (error as ErrorLike) : {}
  const message = e.message ?? String(error)
  const status = httpStatus ?? e.status

  // Meldingen uit de databasefuncties zijn al in het Nederlands.
  if (e.code === 'P0001') return new AppError(message)
  if (e.code === '23505') return new AppError('Er bestaat al een label met deze tekst.')
  if (e.code === '23514') return new AppError('Deze invoer is niet geldig.')
  if (e.code === 'invalid_credentials' || /invalid login credentials/i.test(message)) {
    return new AppError('E-mailadres of wachtwoord klopt niet.')
  }
  if (status === 401) return new AppError('Je sessie is verlopen. Log opnieuw in.')

  const isNetworkError =
    status === 0 ||
    (status !== undefined && status >= 500) ||
    e.name === 'AuthRetryableFetchError' ||
    /failed to fetch|networkerror|network request failed|load failed/i.test(message)
  if (isNetworkError) return new AppError(CONNECTION_MESSAGE)

  return new AppError(`Er ging iets mis: ${message}`)
}

export function errorMessage(error: unknown): string {
  return toAppError(error).message
}
