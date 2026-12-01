import { useEffect, useRef, useState } from 'react'
import { Banknote } from 'lucide-react'
import { formatCoins } from '../utils/format'
import { useToast } from '../context/ToastContext'
import { useWallet } from '../context/WalletContext'

/** Valor em destaque: número grande e "ON" menor ao lado. */
function CashoutValue({ value }) {
  return (
    <span className="cashout-value num">
      {formatCoins(value)} <span className="cashout-unit">ON</span>
    </span>
  )
}

/**
 * Botão de cashout (chamativo). Primeiro clique mostra o valor e pede confirmação,
 * o segundo encerra a aposta. onCashout chama o banco e devolve a aposta atualizada.
 */
export default function CashoutButton({ value, onCashout, onDone }) {
  const toast = useToast()
  const { refresh } = useWallet()
  const [armed, setArmed] = useState(false)
  const [busy, setBusy] = useState(false)
  const timer = useRef(null)

  useEffect(() => () => clearTimeout(timer.current), [])

  async function click() {
    if (!armed) {
      setArmed(true)
      clearTimeout(timer.current)
      timer.current = setTimeout(() => setArmed(false), 4000)
      return
    }
    clearTimeout(timer.current)
    setBusy(true)
    try {
      const bet = await onCashout()
      toast.success(`Cashout feito: ${formatCoins(bet?.payout ?? value)} ON Coins na sua carteira.`)
      refresh()
      onDone?.()
    } catch (e) {
      toast.error(e?.message ?? 'Não foi possível fazer o cashout.')
    } finally {
      setBusy(false)
      setArmed(false)
    }
  }

  return (
    <button
      type="button"
      onClick={click}
      disabled={busy}
      className={`btn-cashout flex w-full items-center justify-center gap-2 rounded-lg px-4 py-3 font-display text-base font-bold uppercase tracking-wide transition ${armed ? 'armed' : ''}`}
    >
      <Banknote className="relative z-10 h-5 w-5 shrink-0" aria-hidden="true" />
      <span className="relative z-10 flex flex-wrap items-center justify-center gap-x-2.5 gap-y-1.5">
        {busy ? (
          'Fazendo cashout…'
        ) : armed ? (
          <>
            Confirmar cashout de <CashoutValue value={value} />
          </>
        ) : (
          <>
            Cashout <CashoutValue value={value} />
          </>
        )}
      </span>
    </button>
  )
}
