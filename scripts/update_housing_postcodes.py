"""Explicitly refresh the reviewed postcode membership CSV from public metadata."""
from datetime import date
import csv,json,urllib.request,sys,re
sys.path.insert(0,'scripts')
from research_statbank import Forms
s=urllib.request.urlopen('https://rkr.statistikbank.dk/statbank5a/SelectVarVal/Define.asp?MainTable=BM011&PLanguage=0&PXSId=0').read().decode('cp1252')
p=Forms();p.feed(s);codes=p.forms['main']['options']['var1']
meta=json.load(urllib.request.urlopen('https://api.statbank.dk/v1/tableinfo/POSTNR2?format=JSON&lang=da'))
areas={'Copenhagen':set('101 147 155 185 165 151 153 157 159 161 163 167 169 173 175 183 187'.split()),'North Zealand':set('201 240 210 250 190 260 270 217 219 223 230'.split()),'Aarhus':{'751'},'Aalborg':{'851'},'Odense':{'461'}}
links={}
for v in meta['variables'][0]['values']:
 c=v['id']
 if len(c)==7 and c.isdigit():links.setdefault(c[3:],set()).add(c[:3])
with open('scripts/config/housing_postcodes.csv','w') as f:
 w=csv.writer(f);w.writerow(['postcode','region','municipalities','cross_boundary','mapping_source'])
 for code in codes:
  members=set()
  for postal,ms in links.items():
   if postal==code or (code=='1000' and 1000<=int(postal)<=1499) or (code=='1500' and 1500<=int(postal)<=1799) or (code=='1800' and 1800<=int(postal)<=1999):members.update(ms)
  for area,ms in areas.items():
   if members&ms:w.writerow([code,area,';'.join(sorted(members)),str(bool(members-ms)).lower(),f'DST POSTNR2 metadata {date.today().isoformat()}'])
