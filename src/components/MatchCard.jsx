import CompetitionLogo from './CompetitionLogo'
import TeamBadge from './TeamBadge'
import { formatDay, formatTime, hasPenalties } from '../utils/format'

/**
 * Linha de confronto. Mostra horário (agendada) ou placar (finalizada).
 */
export default function MatchCard({ match }) {
  const finished = match.status === 'finished'
  return (
    <article className="card flex items-center gap-3 px-4 py-3">
      <div className="flex min-w-0 flex-1 items-center justify-end gap-2.5 text-right">
        <span className="truncate font-medium">{match.home?.name}</span>
        <TeamBadge team={match.home} size="sm" />
      </div>

      <div className="w-20 shrink-0 text-center">
        {/* no celular a coluna da competição some: a logo fica sobre o horário/placar */}
        <CompetitionLogo competition={match.competition} className="mx-auto mb-1 h-9 w-9 md:hidden" />
        {finished ? (
          <>
            <span className="num text-lg font-semibold">
              {match.home_score}
              <span className="px-1 text-faint">:</span>
              {match.away_score}
            </span>
            {hasPenalties(match) && (
              <span className="num block text-xs text-muted">
                pên. {match.home_penalties}:{match.away_penalties}
              </span>
            )}
          </>
        ) : match.scheduled_at ? (
          <>
            <span className="num block text-base font-semibold text-gold-bright">{formatTime(match.scheduled_at)}</span>
            <span className="block text-xs text-muted">{formatDay(match.scheduled_at)}</span>
          </>
        ) : (
          <span className="num text-lg font-semibold text-gold-bright">x</span>
        )}
      </div>

      <div className="flex min-w-0 flex-1 items-center gap-2.5">
        <TeamBadge team={match.away} size="sm" />
        <span className="truncate font-medium">{match.away?.name}</span>
      </div>

      <span className="hidden w-40 shrink-0 items-center justify-end gap-2 text-xs text-muted md:flex">
        <CompetitionLogo competition={match.competition} className="h-10 w-10" />
        <span className="truncate">
          {match.competition?.name}
          {match.stage ? `, ${match.stage}` : ''}
        </span>
      </span>
    </article>
  )
}
