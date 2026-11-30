import { useState } from 'react'

/** Logo da competição. Some se não houver URL ou se a imagem não carregar. */
export default function CompetitionLogo({ competition, className = 'h-5 w-5' }) {
  const [failedUrl, setFailedUrl] = useState(null)
  const url = competition?.logo_url
  if (!url || url === failedUrl) return null
  return <img src={url} alt="" className={`shrink-0 object-contain ${className}`} onError={() => setFailedUrl(url)} />
}
