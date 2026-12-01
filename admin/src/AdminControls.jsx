import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { AdminDialogContext } from './admin-dialog-context'

async function matchesImageFile(file, accept) {
  const bytes = new Uint8Array(await file.slice(0, 12).arrayBuffer())
  const has = (offset, signature) => signature.every((byte, index) => bytes[offset + index] === byte)
  const type = has(0, [255, 216, 255]) ? 'image/jpeg'
    : has(0, [137, 80, 78, 71, 13, 10, 26, 10]) ? 'image/png'
    : has(0, [82, 73, 70, 70]) && has(8, [87, 69, 66, 80]) ? 'image/webp'
    : null
  return type && (!file.type || file.type === type) && accept.split(',').includes(type)
}

export function FilePicker({ buttonText = '选择图片', label = '选择图片文件', onChange, ...props }) {
  const input = useRef(null)
  const [name, setName] = useState('')
  const [error, setError] = useState('')
  useEffect(() => {
    const form = input.current?.form
    const reset = () => { setName(''); setError(''); input.current?.setCustomValidity('') }
    form?.addEventListener('reset', reset)
    return () => form?.removeEventListener('reset', reset)
  }, [])
  return <div className={`file-picker ${props.disabled ? 'is-disabled' : ''}`}>
    <input {...props} ref={input} type="file" aria-label={label} onChange={async (event) => {
      const control = event.target
      const selection = control.files
      const files = Array.from(selection || [])
      control.setCustomValidity('正在验证图片类型，请稍候。')
      setError('')
      const valid = await Promise.all(files.map((file) => matchesImageFile(file, props.accept ?? ''))).catch(() => [])
      if (control.files !== selection) return
      if (valid.length !== files.length || valid.some((result) => !result)) {
        control.value = ''
        setError('文件类型不符。请选择此处支持的静态图片。')
      }
      control.setCustomValidity('')
      setName(Array.from(control.files || []).map((file) => file.name).join('、'))
      onChange?.(event)
    }} />
    <span className="file-picker-button" aria-hidden="true">{buttonText}</span>
    <span className="file-picker-name" title={name} aria-live="polite">{name || '尚未选择文件'}</span>
    {error && <span className="dialog-status" role="alert">{error}</span>}
  </div>
}

export function AdminDialogProvider({ children }) {
  const [request, setRequest] = useState(null)
  const pending = useRef(null)
  const modal = useRef(null)
  const ask = useCallback((message, kind) => {
    if (pending.current) return Promise.resolve(null)
    return new Promise((resolve) => {
      pending.current = resolve
      setRequest({ message, kind })
    })
  }, [])
  const methods = useMemo(() => ({
    prompt: (message) => ask(message, 'prompt'),
    confirm: (message) => ask(message, 'confirm').then(Boolean),
  }), [ask])
  const settle = useCallback((value) => {
    const resolve = pending.current
    pending.current = null
    setRequest(null)
    resolve?.(value)
  }, [])
  useEffect(() => () => { pending.current?.(null) }, [])
  useEffect(() => {
    if (!request) return
    const previous = document.activeElement
    const node = modal.current
    const overflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    node.showModal?.()
    const focusTarget = node.querySelector('textarea') || node.querySelector('button')
    focusTarget?.focus()
    return () => {
      if (node.isConnected && node.open) node.close?.()
      document.body.style.overflow = overflow
      if (previous?.isConnected) previous.focus()
    }
  }, [request])
  return <AdminDialogContext.Provider value={methods}>
    {children}
    {request && <dialog className="dialog action-dialog" ref={modal} aria-labelledby="action-title"
      aria-describedby="action-message" onCancel={(event) => { event.preventDefault(); settle(null) }}>
      <form onSubmit={(event) => {
        event.preventDefault()
        settle(request.kind === 'prompt' ? new FormData(event.currentTarget).get('reason') : true)
      }}>
        <div className="dialog-head"><h3 id="action-title">{request.kind === 'prompt' ? '填写处置说明' : '确认操作'}</h3>
          <button type="button" aria-label="关闭弹窗" onClick={() => settle(null)}>×</button></div>
        <p id="action-message" className="dialog-description">{request.message}</p>
        {request.kind === 'prompt' && <label>处置说明<textarea name="reason" rows={4} /></label>}
        <div className="dialog-actions"><button type="button" className="button ghost" onClick={() => settle(null)}>取消</button>
          <button type="submit" className={`button ${request.kind === 'confirm' ? 'danger' : 'primary'}`}>确认</button></div>
      </form>
    </dialog>}
  </AdminDialogContext.Provider>
}
