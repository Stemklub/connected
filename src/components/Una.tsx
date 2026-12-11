// Una: maskota ConnectEd-a (učenica, ciljna grupa). Slike su u public/una/.
import type { ReactNode } from 'react'

export type UnaPose = 'stoji' | 'stoji-gore' | 'sjedi'

const src = (pose: UnaPose) => `${import.meta.env.BASE_URL}una/una-${pose}.webp`

/** Ukrasna slika (tekst pored nje nosi značenje, pa je alt prazan). */
export function Una({ pose, height, className = '' }: { pose: UnaPose; height: number; className?: string }) {
  return <img className={`una ${className}`} src={src(pose)} alt="" aria-hidden draggable={false} style={{ height }} />
}

/** Una sa oblačićem. */
export function UnaSays({ pose, height = 104, children, testId }: { pose: UnaPose; height?: number; children: ReactNode; testId?: string }) {
  return (
    <div className="una-says" data-testid={testId}>
      <Una pose={pose} height={height} />
      <div className="bubble">{children}</div>
    </div>
  )
}
