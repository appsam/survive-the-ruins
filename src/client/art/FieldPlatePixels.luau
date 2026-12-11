--!strict
-- RGBA source pages have a four-byte width/height prefix. Average samples in
-- premultiplied alpha so transparent backing never darkens the silhouette.
local Pixels = {}
local function sample(raw: buffer, width: number, x: number, y: number, step: number): number
	local near=math.floor(step/4)
	local far=math.min(step-1,math.floor(step*3/4))
	local a=buffer.readu32(raw,4+((y+near)*width+x+near)*4)
	local b=buffer.readu32(raw,4+((y+near)*width+x+far)*4)
	local c=buffer.readu32(raw,4+((y+far)*width+x+near)*4)
	local d=buffer.readu32(raw,4+((y+far)*width+x+far)*4)
	local wa,wb,wc,wd=bit32.rshift(a,24),bit32.rshift(b,24),bit32.rshift(c,24),bit32.rshift(d,24)
	local total=wa+wb+wc+wd
	if total==0 then return 0 end
	local function channel(shift: number)
		return math.round((bit32.extract(a,shift,8)*wa+bit32.extract(b,shift,8)*wb+
			bit32.extract(c,shift,8)*wc+bit32.extract(d,shift,8)*wd)/total)
	end
	return bit32.bor(channel(0),bit32.lshift(channel(8),8),bit32.lshift(channel(16),16),bit32.lshift(math.round(total/4),24))
end

function Pixels.resize(raw: buffer, width: number, x: number, y: number, w: number, h: number, step: number, checkpoint: (() -> ())?): buffer
	local out=buffer.create((w/step)*(h/step)*4)
	if step==1 then
		for row=0,h-1 do buffer.copy(out,row*w*4,raw,4+((y+row)*width+x)*4,w*4) end
		return out
	end
	local offset=0
	for row=y,y+h-1,step do
		for col=x,x+w-1,step do
			buffer.writeu32(out,offset,sample(raw,width,col,row,step))
			offset+=4
		end
		if checkpoint then checkpoint() end
	end
	return out
end

-- One cached RichText mosaic per source and one label per displayed copy,
-- including devices that cannot allocate a single additional editable image.
function Pixels.markup(rgba: buffer, edge: number): string
	local lines={}
	local height=math.round(edge*.56)
	for line=0,height-1 do
		local y=math.min(edge-1,math.floor((line+.5)*edge/height))
		local row={}
		local last=-1
		for x=0,edge-1 do
			local p=buffer.readu32(rgba,(y*edge+x)*4)
			if bit32.rshift(p,24)<48 then
				table.insert(row," ")
			else
				local color=bit32.bor(bit32.band(p,0xF8F8F8),0x030303)
				if color~=last then
					if last~=-1 then table.insert(row,"</font>") end
					table.insert(row,string.format('<font color="#%02x%02x%02x">',bit32.extract(color,0,8),bit32.extract(color,8,8),bit32.extract(color,16,8)))
					last=color
				end
				table.insert(row,"█")
			end
		end
		if last~=-1 then table.insert(row,"</font>") end
		table.insert(lines,table.concat(row))
	end
	return table.concat(lines,"\n")
end
return table.freeze(Pixels)
