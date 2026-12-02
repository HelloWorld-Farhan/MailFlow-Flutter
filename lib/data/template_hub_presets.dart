import 'package:flutter/material.dart';

enum HubButtonPlacement { center, left, split, bottomBar, card, minimal }

class TemplateHubPreset {
  final String id;
  final String title;
  final String category;
  final String buttonStyleLabel;
  final Color accentColor;
  final String subject;
  final String htmlBody;

  const TemplateHubPreset({
    required this.id,
    required this.title,
    required this.category,
    required this.buttonStyleLabel,
    required this.accentColor,
    required this.subject,
    required this.htmlBody,
  });
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

String _buildPresetHtml({
  required Color accent,
  required HubButtonPlacement placement,
  required String badge,
  required String heading,
  required String greeting,
  required String paragraph1,
  required String paragraph2,
  required String primaryLabel,
  required String primaryUrl,
  String? secondaryLabel,
  String? secondaryUrl,
  required String signOff,
}) {
  final c = _hex(accent);
  final btnPrimary =
      '<a href="$primaryUrl" style="display:inline-block;padding:11px 20px;background-color:$c;color:#FFFFFF;text-decoration:none;border-radius:10px;font-weight:700;font-size:13px;">$primaryLabel</a>';
  final btnSecondary = (secondaryLabel != null && secondaryUrl != null)
      ? '<a href="$secondaryUrl" style="display:inline-block;padding:10px 18px;background-color:#F1F5F9;color:#1E293B;border:1px solid #CBD5E1;text-decoration:none;border-radius:10px;font-weight:600;font-size:13px;margin-left:8px;">$secondaryLabel</a>'
      : '';

  String ctaBlock;
  switch (placement) {
    case HubButtonPlacement.center:
      ctaBlock = '<div style="text-align:center;margin:20px 0;">$btnPrimary</div>';
      break;
    case HubButtonPlacement.left:
      ctaBlock = '<div style="text-align:left;margin:18px 0;">$btnPrimary</div>';
      break;
    case HubButtonPlacement.split:
      ctaBlock = '<div style="text-align:left;margin:18px 0;">$btnPrimary$btnSecondary</div>';
      break;
    case HubButtonPlacement.bottomBar:
      ctaBlock =
          '<div style="margin-top:20px;padding:14px;background-color:#F8FAFC;border-top:2px solid $c;border-radius:10px;text-align:center;">$btnPrimary$btnSecondary</div>';
      break;
    case HubButtonPlacement.card:
      ctaBlock =
          '<div style="margin:18px 0;padding:16px;background-color:#F4F8FF;border:1px solid #E2E8F0;border-left:4px solid $c;border-radius:10px;">$btnPrimary$btnSecondary</div>';
      break;
    case HubButtonPlacement.minimal:
      ctaBlock =
          '<p style="margin:16px 0;"><a href="$primaryUrl" style="color:$c;font-weight:700;text-decoration:underline;">$primaryLabel &rarr;</a>'
          '${secondaryLabel != null && secondaryUrl != null ? ' &nbsp;|&nbsp; <a href="$secondaryUrl" style="color:#475569;font-weight:600;">$secondaryLabel</a>' : ''}</p>';
      break;
  }

  return '''<div style="font-family:Segoe UI,Arial,sans-serif;max-width:560px;margin:0 auto;background:#FFFFFF;border:1px solid #E2E8F0;border-radius:14px;padding:22px;color:#1E293B;">
  <div style="margin-bottom:12px;">
    <span style="display:inline-block;padding:4px 10px;border-radius:999px;background-color:${c}1A;color:$c;font-size:11px;font-weight:700;">$badge</span>
  </div>
  <h2 style="margin:0 0 12px 0;font-size:18px;color:#0F172A;">$heading</h2>
  <p style="margin:0 0 10px 0;font-size:14px;line-height:1.6;color:#334155;">$greeting</p>
  <p style="margin:0 0 10px 0;font-size:14px;line-height:1.6;color:#334155;">$paragraph1</p>
  <p style="margin:0 0 6px 0;font-size:14px;line-height:1.6;color:#334155;">$paragraph2</p>
  $ctaBlock
  <p style="margin:16px 0 0 0;font-size:13px;line-height:1.5;color:#64748B;">$signOff</p>
</div>''';
}

final List<TemplateHubPreset> kTemplateHubPresets = [
  TemplateHubPreset(
    id: 'hub_01',
    title: 'Software Engineer Application',
    category: 'Job Outreach',
    buttonStyleLabel: 'Center CTA',
    accentColor: const Color(0xFF2563EB),
    subject: 'Application for Software Engineer Role — Resume & Portfolio',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF2563EB),
      placement: HubButtonPlacement.center,
      badge: 'JOB APPLICATION',
      heading: 'Software Engineer Candidate',
      greeting: 'Hi Hiring Team,',
      paragraph1: 'I am excited to apply for the Software Engineer opening. I specialize in building fast, reliable mobile and backend applications.',
      paragraph2: 'Please find my updated resume linked below for your review.',
      primaryLabel: 'View My Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      signOff: 'Best regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_02',
    title: 'Full-Stack Dev (Resume + GitHub)',
    category: 'Engineering',
    buttonStyleLabel: 'Split Dual Buttons',
    accentColor: const Color(0xFF0EA5E9),
    subject: 'Full-Stack Developer — Projects, GitHub & Resume',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF0EA5E9),
      placement: HubButtonPlacement.split,
      badge: 'FULL-STACK',
      heading: 'Full-Stack Engineering Profile',
      greeting: 'Hello,',
      paragraph1: 'I build scalable Flutter, Node.js, and cloud-native products with strong attention to performance and clean UI.',
      paragraph2: 'Explore my resume and recent open-source repositories below:',
      primaryLabel: 'Open Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'GitHub Profile',
      secondaryUrl: 'https://github.com/your-username',
      signOff: 'Thanks & regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_03',
    title: 'Internship Outreach',
    category: 'Student / Grad',
    buttonStyleLabel: 'Bottom Bar CTA',
    accentColor: const Color(0xFF10B981),
    subject: 'Internship Inquiry — Eager to Contribute to Your Team',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF10B981),
      placement: HubButtonPlacement.bottomBar,
      badge: 'INTERNSHIP',
      heading: 'Software Engineering Intern',
      greeting: 'Dear Recruiter,',
      paragraph1: 'I am reaching out to express my strong interest in an upcoming internship opportunity on your engineering team.',
      paragraph2: 'I have shipped real-world apps and would love to bring my energy and fast learning pace to your projects.',
      primaryLabel: 'View Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'LinkedIn',
      secondaryUrl: 'https://linkedin.com/in/your-profile',
      signOff: 'Warm regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_04',
    title: 'Cold Recruiter Follow-Up',
    category: 'Follow-Up',
    buttonStyleLabel: 'Left Card Accent',
    accentColor: const Color(0xFF6366F1),
    subject: 'Quick Follow-Up on My Recent Application',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF6366F1),
      placement: HubButtonPlacement.card,
      badge: 'FOLLOW-UP',
      heading: 'Following Up on My Profile',
      greeting: 'Hi there,',
      paragraph1: 'I wanted to briefly follow up on my recent application and reiterate my enthusiasm for joining your team.',
      paragraph2: 'For convenience, my resume and Naukri profile are linked below.',
      primaryLabel: 'Updated Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'Naukri Profile',
      secondaryUrl: 'https://www.naukri.com/mnjuser/profile',
      signOff: 'Best,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_05',
    title: 'Referral Request',
    category: 'Networking',
    buttonStyleLabel: 'Minimal Inline Link',
    accentColor: const Color(0xFF0D9488),
    subject: 'Quick Referral Request — Interested in Open Role',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF0D9488),
      placement: HubButtonPlacement.minimal,
      badge: 'REFERRAL',
      heading: 'Referral Request',
      greeting: 'Hi [Name],',
      paragraph1: 'Hope you are doing great! I noticed an opening on your team that aligns closely with my background.',
      paragraph2: 'If you are open to referring me, I would be truly grateful. My resume is attached via link below.',
      primaryLabel: 'View Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'LinkedIn',
      secondaryUrl: 'https://linkedin.com/in/your-profile',
      signOff: 'Appreciate your time,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_06',
    title: 'Portfolio Showcase',
    category: 'Creative / UI',
    buttonStyleLabel: 'Center CTA',
    accentColor: const Color(0xFF8B5CF6),
    subject: 'Product & UI Portfolio — Recent Case Studies',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF8B5CF6),
      placement: HubButtonPlacement.center,
      badge: 'PORTFOLIO',
      heading: 'Selected Design & Product Work',
      greeting: 'Hello,',
      paragraph1: 'I design intuitive user interfaces and high-conversion digital experiences across mobile and web.',
      paragraph2: 'Take a look at my latest portfolio and resume below.',
      primaryLabel: 'Explore Portfolio',
      primaryUrl: 'https://your-portfolio.com',
      signOff: 'Cheers,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_07',
    title: 'Freelance Project Pitch',
    category: 'Freelance',
    buttonStyleLabel: 'Left CTA',
    accentColor: const Color(0xFFD97706),
    subject: 'Helping You Ship Faster — Freelance Mobile & Web Dev',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFFD97706),
      placement: HubButtonPlacement.left,
      badge: 'FREELANCE PITCH',
      heading: 'Ready to Build Your Next Release',
      greeting: 'Hi [Client Name],',
      paragraph1: 'I saw your product roadmap and would love to help you deliver high-performance features on schedule.',
      paragraph2: 'Check out my recent client work and availability below.',
      primaryLabel: 'View Case Studies',
      primaryUrl: 'https://your-portfolio.com',
      signOff: 'Best regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_08',
    title: 'Startup Founder Outreach',
    category: 'Startup',
    buttonStyleLabel: 'Split Dual Buttons',
    accentColor: const Color(0xFF334155),
    subject: 'Builder Interested in Joining Your Early-Stage Team',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF334155),
      placement: HubButtonPlacement.split,
      badge: 'STARTUP',
      heading: '0-to-1 Product Builder',
      greeting: 'Hi [Founder Name],',
      paragraph1: 'Love what you are building! I thrive in fast-moving teams where ownership, speed, and product polish matter.',
      paragraph2: 'Here are my shipped projects and resume if you are hiring builders.',
      primaryLabel: 'View Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'GitHub',
      secondaryUrl: 'https://github.com/your-username',
      signOff: 'Keep building,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_09',
    title: 'UI/UX Designer Application',
    category: 'Design',
    buttonStyleLabel: 'Bottom Bar CTA',
    accentColor: const Color(0xFFE11D48),
    subject: 'UI/UX Designer Application — Figma & Dribbble Links',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFFE11D48),
      placement: HubButtonPlacement.bottomBar,
      badge: 'UI / UX DESIGN',
      heading: 'Product & Interaction Designer',
      greeting: 'Hello Design Team,',
      paragraph1: 'I craft clean, accessible interfaces and design systems that users love interacting with every day.',
      paragraph2: 'Browse my design showcase and resume below.',
      primaryLabel: 'View Dribbble',
      primaryUrl: 'https://dribbble.com/your-profile',
      secondaryLabel: 'Resume',
      secondaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      signOff: 'Warmly,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_10',
    title: 'Data & ML Engineer',
    category: 'Data / AI',
    buttonStyleLabel: 'Left Card Accent',
    accentColor: const Color(0xFF0891B2),
    subject: 'Data / ML Engineer — Applied Models & Resume',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF0891B2),
      placement: HubButtonPlacement.card,
      badge: 'DATA & AI',
      heading: 'Machine Learning & Analytics',
      greeting: 'Hi Team,',
      paragraph1: 'I build production data pipelines and ML models that turn raw telemetry into measurable business impact.',
      paragraph2: 'My resume and GitHub notebooks are linked below.',
      primaryLabel: 'View Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'GitHub',
      secondaryUrl: 'https://github.com/your-username',
      signOff: 'Sincerely,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_11',
    title: 'Post-Interview Thank You',
    category: 'Interview',
    buttonStyleLabel: 'Minimal Inline Link',
    accentColor: const Color(0xFF16A34A),
    subject: 'Thank You for the Great Conversation Today!',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF16A34A),
      placement: HubButtonPlacement.minimal,
      badge: 'THANK YOU',
      heading: 'Thank You for Your Time',
      greeting: 'Hi [Interviewer Name],',
      paragraph1: 'Thank you so much for speaking with me today. Learning more about your roadmap made me even more excited about the role.',
      paragraph2: 'Sharing my portfolio link again in case it helps during your team debrief.',
      primaryLabel: 'Portfolio & Links',
      primaryUrl: 'https://your-portfolio.com',
      signOff: 'Best regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_12',
    title: 'Hackathon / Open-Source Collab',
    category: 'Community',
    buttonStyleLabel: 'Center CTA',
    accentColor: const Color(0xFF7C3AED),
    subject: 'Collaboration Idea — Open-Source & Product Build',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF7C3AED),
      placement: HubButtonPlacement.center,
      badge: 'COLLABORATION',
      heading: 'Let’s Build Something Together',
      greeting: 'Hey [Name],',
      paragraph1: 'I have been following your work on GitHub and would love to collaborate on an upcoming release or hackathon project.',
      paragraph2: 'Here is my GitHub profile to check out what I have been shipping lately.',
      primaryLabel: 'View GitHub',
      primaryUrl: 'https://github.com/your-username',
      signOff: 'Talk soon,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_13',
    title: 'Executive Client Proposal',
    category: 'Business',
    buttonStyleLabel: 'Left Card Accent',
    accentColor: const Color(0xFF1E3A8A),
    subject: 'Project Proposal & Timeline for Your Review',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF1E3A8A),
      placement: HubButtonPlacement.card,
      badge: 'PROPOSAL',
      heading: 'Project Scope & Deliverables',
      greeting: 'Dear [Client Name],',
      paragraph1: 'Thank you for discussing your goals with us. We have prepared a concise proposal covering milestones and deliverables.',
      paragraph2: 'You can review the full document using the link below.',
      primaryLabel: 'Open Proposal',
      primaryUrl: 'https://drive.google.com/file/d/your-proposal-id/view',
      signOff: 'Best regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_14',
    title: 'Partnership Inquiry',
    category: 'Business',
    buttonStyleLabel: 'Split Dual Buttons',
    accentColor: const Color(0xFF0284C7),
    subject: 'Strategic Partnership Opportunity',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF0284C7),
      placement: HubButtonPlacement.split,
      badge: 'PARTNERSHIP',
      heading: 'Exploring a Mutual Partnership',
      greeting: 'Hello [Partner Name],',
      paragraph1: 'We admire your reach and believe a joint integration or co-marketing initiative could benefit both our audiences.',
      paragraph2: 'Learn more about our platform and connect on LinkedIn below.',
      primaryLabel: 'Visit Website',
      primaryUrl: 'https://your-portfolio.com',
      secondaryLabel: 'LinkedIn',
      secondaryUrl: 'https://linkedin.com/in/your-profile',
      signOff: 'Warm regards,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_15',
    title: 'Webinar / Demo Invitation',
    category: 'Events',
    buttonStyleLabel: 'Center CTA',
    accentColor: const Color(0xFFEA580C),
    subject: 'You’re Invited: Live Product Walkthrough This Week',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFFEA580C),
      placement: HubButtonPlacement.center,
      badge: 'LIVE EVENT',
      heading: 'Join Our Live Walkthrough',
      greeting: 'Hi there,',
      paragraph1: 'We are hosting a short 20-minute live session covering automation workflows, tips, and Q&A.',
      paragraph2: 'Reserve your spot with one click below.',
      primaryLabel: 'Reserve Seat',
      primaryUrl: 'https://your-portfolio.com/event',
      signOff: 'See you there,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_16',
    title: 'Product Release Newsletter',
    category: 'Updates',
    buttonStyleLabel: 'Bottom Bar CTA',
    accentColor: const Color(0xFF2563EB),
    subject: 'What’s New: Faster Performance & Fresh Features',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF2563EB),
      placement: HubButtonPlacement.bottomBar,
      badge: 'RELEASE NOTES',
      heading: 'New Release Highlights',
      greeting: 'Hello,',
      paragraph1: 'We just shipped major speed improvements, smoother animations, and brand-new workflow shortcuts.',
      paragraph2: 'Check out the full changelog and try the latest update now.',
      primaryLabel: 'See What’s New',
      primaryUrl: 'https://your-portfolio.com/changelog',
      signOff: 'Thanks for using our app,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_17',
    title: 'SaaS Demo Request Follow-Up',
    category: 'Sales',
    buttonStyleLabel: 'Left CTA',
    accentColor: const Color(0xFF1D4ED8),
    subject: 'Your Personalized Product Demo Link',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF1D4ED8),
      placement: HubButtonPlacement.left,
      badge: 'PRODUCT DEMO',
      heading: 'Ready When You Are',
      greeting: 'Hi [Name],',
      paragraph1: 'Thanks for checking us out! Here is a quick interactive overview tailored to your team’s workflow.',
      paragraph2: 'Click below whenever you are ready to explore.',
      primaryLabel: 'Launch Demo',
      primaryUrl: 'https://your-portfolio.com/demo',
      signOff: 'Best,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_18',
    title: 'Academic / Research Outreach',
    category: 'Academic',
    buttonStyleLabel: 'Minimal Inline Link',
    accentColor: const Color(0xFF0F766E),
    subject: 'Research Collaboration & Paper Summary',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF0F766E),
      placement: HubButtonPlacement.minimal,
      badge: 'RESEARCH',
      heading: 'Research Assistant Inquiry',
      greeting: 'Dear Professor [Name],',
      paragraph1: 'I read your recent publication with great interest and would be honored to contribute to your lab’s upcoming experiments.',
      paragraph2: 'My CV and coding samples are linked below for your consideration.',
      primaryLabel: 'View Academic CV',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      signOff: 'Respectfully,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_19',
    title: 'Friendly Check-In / Re-Engage',
    category: 'Follow-Up',
    buttonStyleLabel: 'Left Card Accent',
    accentColor: const Color(0xFF4F46E5),
    subject: 'Checking In — Any Updates on Your End?',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF4F46E5),
      placement: HubButtonPlacement.card,
      badge: 'CHECK-IN',
      heading: 'Just Checking In',
      greeting: 'Hi [Name],',
      paragraph1: 'Hope your week is going well! Wanted to circle back and see if you had a chance to review my previous note.',
      paragraph2: 'Happy to share any additional details or hop on a quick call.',
      primaryLabel: 'View My Profile',
      primaryUrl: 'https://linkedin.com/in/your-profile',
      signOff: 'Best wishes,<br/>Your Name',
    ),
  ),
  TemplateHubPreset(
    id: 'hub_20',
    title: 'Naukri / Job Portal Quick Apply',
    category: 'Job Outreach',
    buttonStyleLabel: 'Split Dual Buttons',
    accentColor: const Color(0xFF059669),
    subject: 'Immediate Joiner — Full Profile & Resume Attached',
    htmlBody: _buildPresetHtml(
      accent: const Color(0xFF059669),
      placement: HubButtonPlacement.split,
      badge: 'IMMEDIATE JOINER',
      heading: 'Application & Verified Links',
      greeting: 'Hello Hiring Manager,',
      paragraph1: 'I am actively interviewing and available to join immediately. My skills match your role requirements closely.',
      paragraph2: 'Access my resume and Naukri profile directly below.',
      primaryLabel: 'Download Resume',
      primaryUrl: 'https://drive.google.com/file/d/your-resume-id/view',
      secondaryLabel: 'Naukri Profile',
      secondaryUrl: 'https://www.naukri.com/mnjuser/profile',
      signOff: 'Regards,<br/>Your Name',
    ),
  ),
];
